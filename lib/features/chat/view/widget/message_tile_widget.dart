import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/highlight_text_widget.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/repository/sticker_repository.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_export_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_downloads_export_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_music_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_voice_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/document_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/image_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_photo_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_video_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/parent_message.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sender_name_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_message_widget.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/reply_preview_style.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_pack_sheet.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_player_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_player_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_swipe_to_reply.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_emoji.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_reaction_display_policy.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_animated_message_emoji.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_picker_sheet.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_animated_reaction_icon.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_animation_controller.dart';
import 'package:telware_cross_platform/features/chat/utils/forward_message_navigation.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_delete_policy.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_grouping.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_message_bubble_surface.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_message_delete_dialog.dart';
import 'package:telware_cross_platform/features/chat/view/widget/stickerbot_inline_keyboard.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/home/repository/home_remote_repository.dart';


import '../../../../core/models/chat_model.dart';
import '../screens/create_chat_screen.dart';
import 'announcement_message_extention.dart';

import 'floating_menu_overlay.dart';

class MessageTileWidget extends ConsumerWidget {
  final MessageModel messageModel;
  final String chatId;
  final bool isSentByMe;
  final bool autoDownloadEligible;
  final bool isCurrentUserAuthor;
  final bool showInfo;
  final Color nameColor;
  final Color imageColor;
  final List<MapEntry<int, int>> highlights;
  final void Function(String?) onDownloadTap;
  final void Function(int uploadId, String filePath)? onMediaItemDownloaded;
  final Function(MessageModel) onReply;
  final Function(MessageModel) onEdit;
  final Function(MessageModel) onLongPress;
  final Function(MessageModel) onPin;
  final Function()? onPress;
  final VoidCallback? onTapOverride;
  final MessageModel? parentMessage;
  final List<MessageModel>? thread;
  final ChatModel? chat;
  final bool showExtention;
  final ZenoraReactionPolicy reactionPolicy;
  final Future<void> Function(String emoji)? onReact;
  final VoidCallback? onReactionDetails;
  final VoidCallback? onBotStart;
  final String? highlightedReactionEmoji;
  final int? highlightedUploadId;
  final bool selectionGestureManagedByParent;
  final bool enableSwipeReply;
  final ZenoraMessageGroupPosition groupPosition;
  final Listenable? bubbleRepaint;
  final void Function(String messageId, Color accentColor)? onOpenReplyPreview;

  const MessageTileWidget(
      {super.key,
      required this.messageModel,
      required this.chatId,
      required this.isSentByMe,
      this.autoDownloadEligible = false,
      this.isCurrentUserAuthor = false,
      this.showInfo = false,
      this.nameColor = Palette.primary,
      this.imageColor = Palette.primary,
      this.highlights = const [],
      required this.onDownloadTap,
      this.onMediaItemDownloaded,
      required this.onReply,
      required this.onEdit,
      required this.onLongPress,
      required this.onPress,
      this.onTapOverride,
      required this.onPin,
      this.parentMessage,
      this.thread,
      this.chat,
      this.showExtention=true,
      this.reactionPolicy = const ZenoraReactionPolicy(),
      this.onReact,
      this.onReactionDetails,
      this.onBotStart,
      this.highlightedReactionEmoji,
      this.highlightedUploadId,
      this.selectionGestureManagedByParent = false,
      this.enableSwipeReply = true,
      this.groupPosition = ZenoraMessageGroupPosition.single,
      this.bubbleRepaint,
      this.onOpenReplyPreview});


  Future<void> _showGroupMessageReaders(
    BuildContext context, {
    required int roomId,
    required int messageId,
    required int readByCount,
  }) async {
    if (roomId <= 0 || messageId <= 0) return;
    final future = ZenoraApiClient.instance.fetchGroupMessageReaders(
      roomId: roomId,
      messageId: messageId,
    );
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: ZenoraThemeColors.of(dialogContext).composerSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: MediaQuery.of(dialogContext).size.height * 0.72,
          ),
          child: FutureBuilder<Map<String, dynamic>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError || !snapshot.hasData) {
                return Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, color: Colors.redAccent, size: 28),
                      const SizedBox(height: 10),
                      const Text('Could not load message readers'),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                );
              }
              final payload = snapshot.data!;
              final rawCount = payload['reader_count'];
              final serverCount = rawCount is num
                  ? rawCount.toInt()
                  : int.tryParse(rawCount?.toString() ?? '') ?? 0;
              // The server's durable tick count survives the seven-day
              // reader-detail retention window and large-group restrictions.
              final count = readByCount > serverCount ? readByCount : serverCount;
              if (payload['readers_available'] == false) {
                return Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.groups_outlined, size: 32),
                      const SizedBox(height: 12),
                      Text('Read by $count members',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      const Text(
                        'Individual reader details are available for groups with up to 100 members.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                );
              }
              final readers = payload['readers'] is List
                  ? (payload['readers'] as List)
                      .whereType<Map>()
                      .map((row) => row.map(
                            (key, value) => MapEntry(key.toString(), value),
                          ))
                      .toList(growable: false)
                  : const <Map<String, dynamic>>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 12, 12),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Read by',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text('$count', style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText)),
                        IconButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  if (readers.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No reader details are currently available.'),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: readers.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, indent: 66),
                        itemBuilder: (context, index) {
                          final reader = readers[index];
                          final name = (reader['display_name'] ?? '').toString().trim().isNotEmpty
                              ? (reader['display_name'] ?? '').toString()
                              : (reader['username'] ?? 'ZenoraChat user').toString();
                          final avatarUrl = ZenoraApiClient.instance.avatarThumbnailUrl(
                            (reader['avatar_path'] ?? '').toString(),
                          );
                          final rawUnix = reader['read_at_unix'];
                          final readUnix = rawUnix is num
                              ? rawUnix.toInt()
                              : int.tryParse(rawUnix?.toString() ?? '') ?? 0;
                          final timeLabel = readUnix > 0
                              ? DateFormat('MMM d, HH:mm').format(
                                  DateTime.fromMillisecondsSinceEpoch(readUnix * 1000).toLocal(),
                                )
                              : '';
                          final avatarFuture = avatarUrl.isEmpty
                              ? Future<Uint8List?>.value(null)
                              : ZenoraApiClient.instance.downloadProtectedBytes(avatarUrl);
                          return ListTile(
                            leading: FutureBuilder<Uint8List?>(
                              future: avatarFuture,
                              builder: (context, avatarSnapshot) {
                                final bytes = avatarSnapshot.data;
                                return CircleAvatar(
                                  backgroundColor: Palette.primary,
                                  backgroundImage:
                                      bytes != null ? MemoryImage(bytes) : null,
                                  child: bytes == null
                                      ? Text(name.isNotEmpty
                                          ? name.substring(0, 1).toUpperCase()
                                          : '?')
                                      : null,
                                );
                              },
                            ),
                            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: Text(
                              timeLabel,
                              style: TextStyle(fontSize: 11, color: ZenoraThemeColors.of(context).composerSecondaryText),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  // Function to format timestamp to "hh:mm AM/PM"
  String formatTimestamp(DateTime timestamp) {
    final DateFormat formatter = DateFormat('hh:mm a');
    return formatter.format(timestamp);
  }

  bool get _useReplyPreviewIdentityAccent =>
      shouldUseReplyPreviewIdentityAccent(
        isOutgoing: isSentByMe,
        isChannel: chat?.type == ChatType.channel,
        isChannelGroupMirror: messageModel.isChannelGroupMirror,
      );

  Color _replyPreviewAccentColor() {
    final preview = messageModel.replyPreview ?? const <String, dynamic>{};
    final parent = parentMessage;
    final senderType = (preview['sender_type'] ??
            parent?.searchSenderType ??
            '')
        .toString()
        .trim()
        .toLowerCase();
    final senderRoomId = (preview['sender_room_id'] ??
            preview['channel_room_id'] ??
            preview['channel_source_room_id'] ??
            parent?.searchSenderRoomId ??
            '')
        .toString()
        .trim();

    if (senderType == 'channel') {
      final roomId = senderRoomId.isNotEmpty
          ? senderRoomId
          : (chat?.type == ChatType.channel ? chatId : '');
      if (roomId.isNotEmpty) {
        return ZenoraAvatarAccent.forIdentityKey('channel:$roomId');
      }
    }
    if (chat?.type == ChatType.channel) {
      return ZenoraAvatarAccent.forChat(type: 'channel', roomId: chatId);
    }
    return ZenoraAvatarAccent.forUserId(
      preview['sender_id'] ?? parent?.senderId ?? messageModel.senderId,
    );
  }

  VoidCallback? _replyPreviewTap() {
    final callback = onOpenReplyPreview;
    if (callback == null) return null;
    final targetId = (messageModel.replyPreview?['message_id'] ??
            parentMessage?.id ??
            '')
        .toString()
        .trim();
    if ((int.tryParse(targetId) ?? 0) <= 0) return null;
    final accent = _replyPreviewAccentColor();
    return () => callback(targetId, accent);
  }

  Widget textMessage(BuildContext context, keyValue, ref, String text) {
    final themeColors = ZenoraThemeColors.of(context);
    // Sticker Bot's /start command is a link-like action, not an inline
    // keyboard payload. Reuse the chat's normal send path when tapped.
    final isBotStartCommand = chat?.accountType == 'bot' &&
        text.trim().toLowerCase() == '/start';
    final isStandaloneEmoji = !isBotStartCommand &&
        isSingleEmojiMessageText(text);
    final Widget messageBody = isStandaloneEmoji
        ? ZenoraAnimatedMessageEmoji(
            key: ValueKey(
              '$keyValue${MessageKeys.messageContentPostfix.value}',
            ),
            emoji: text.trim(),
            size: 54,
          )
        : HighlightTextWidget(
            key: ValueKey(
                '$keyValue${MessageKeys.messageContentPostfix.value}'),
            text: text,
            normalStyle: TextStyle(
              color: isBotStartCommand
                  ? Palette.accent
                  : (isSentByMe
                      ? themeColors.outgoingBubbleText
                      : themeColors.incomingText),
              fontSize: 16,
              decoration: isBotStartCommand ? TextDecoration.underline : null,
              decorationColor: Palette.accent,
            ),
            highlightStyle: TextStyle(
              color: isSentByMe
                  ? themeColors.outgoingBubbleText
                  : themeColors.incomingText,
              fontSize: 16,
              backgroundColor: const Color.fromRGBO(246, 225, 2, 0.43),
            ),
            highlights: highlights,
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SenderNameWidget(
          keyValue,
          nameColor,
          showInfo: showInfo,
          isSentByMe: isSentByMe,
          userId: messageModel.senderId,
          senderDisplayName: messageModel.searchSenderDisplayName,
          physicalLeftAlignment: true,
          // Linked-channel mirrors are displayed inside the group timeline,
          // but their original author's group role is private channel metadata.
          isGroup: chat?.type == ChatType.group &&
              !messageModel.isChannelGroupMirror,
          isChannelGroupMirror: messageModel.isChannelGroupMirror,
          roomId: int.tryParse(chatId) ?? 0,
        ),
        if (parentMessage != null || messageModel.replyPreview?.isNotEmpty == true)
          ParentMessage(
            parentMessage: parentMessage,
            replyPreview: messageModel.replyPreview,
            onTap: _replyPreviewTap(),
            accentColor: _replyPreviewAccentColor(),
            useIdentityAccent: _useReplyPreviewIdentityAccent,
            isOutgoing: isSentByMe,
          ),
        if (text.trim().isNotEmpty)
          isBotStartCommand && onBotStart != null
              ? Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: onBotStart,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: messageBody,
                    ),
                  ),
                )
              : messageBody,
      ],
    );
  }

  Future<void> _openReactionPicker(BuildContext context) {
    return ZenoraReactionPickerSheet.show(
      context,
      policy: reactionPolicy,
      onSelected: (emoji, sourceGlobalPosition) {
        final callback = onReact;
        if (callback == null || !reactionPolicy.allows(emoji)) return;
        final wasAlreadyReacted = messageModel.reactions.any(
          (reaction) => reaction.emoji == emoji && reaction.reacted,
        );
        unawaited(() async {
          // A failed server write must never produce a success animation.
          await callback(emoji);
          if (!wasAlreadyReacted) {
            ZenoraReactionAnimationController.play(
              messageId: int.tryParse(messageModel.id ?? '') ?? 0,
              emoji: emoji,
              source: ZenoraReactionAnimationSource.local,
              sourceGlobalPosition: sourceGlobalPosition,
            );
          }
        }());
      },
    );
  }

  Widget _buildReactionAvatarImage(BuildContext context, String rawAvatarUrl) {
    final avatarFuture =
        ZenoraApiClient.instance.downloadReactionAvatarBytes(rawAvatarUrl);
    return FutureBuilder<Uint8List?>(
      future: avatarFuture,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) {
          return ColoredBox(
            color: ZenoraThemeColors.of(context).composerSurface,
            child: Center(
              child: Icon(
                Icons.person,
                size: 10,
                color: ZenoraThemeColors.of(context).composerSecondaryText,
              ),
            ),
          );
        }
        return Image.memory(
          bytes,
          width: 16,
          height: 16,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
        );
      },
    );
  }

  Widget _buildReactionAvatarStack(BuildContext context, MessageReaction reaction) {
    final themeColors = ZenoraThemeColors.of(context);
    final avatarSurface = isSentByMe
        ? themeColors.outgoingReplySurface
        : themeColors.incomingReplySurface;
    final avatars = reaction.avatars.take(3).toList(growable: false);
    if (avatars.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      width: 34,
      height: 18,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var index = 0; index < avatars.length; index++)
            PositionedDirectional(
              start: index * 8.0,
              top: 0,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: avatarSurface,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: reaction.reacted
                        ? themeColors.primaryAccent.withOpacity(.88)
                        : themeColors.secondaryText.withOpacity(0.38),
                    width: 1,
                  ),
                ),
                child: ClipOval(
                  child: _buildReactionAvatarImage(context, avatars[index].url),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatReactionCount(int count) {
    if (count < 1000) return count.toString();
    if (count < 1000000) {
      final value = count / 1000;
      final digits = count < 10000 ? 1 : 0;
      return '${value.toStringAsFixed(digits).replaceAll(RegExp(r'\\.0
    if (!reactionPolicy.enabled ||
        messageModel.reactions.isEmpty ||
        int.tryParse(messageModel.id ?? '') == null) {
      return const SizedBox.shrink();
    }
    final themeColors = ZenoraThemeColors.of(context);
    final identitiesHidden = chat?.type == ChatType.channel ||
        messageModel.reactionIdentitiesHidden;
    final showCounter = ZenoraReactionDisplayPolicy.showsCounter(chat?.type);
    final capsuleSurface = isSentByMe
        ? themeColors.outgoingReplySurface
        : themeColors.incomingReplySurface;
    final selectedSurface = Color.alphaBlend(
      themeColors.primaryAccent.withOpacity(.16),
      capsuleSurface,
    );
    final highlightedSurface = Color.alphaBlend(
      themeColors.primaryAccent.withOpacity(.24),
      capsuleSurface,
    );
    final orderedReactions =
        MessageReaction.sortedForDisplay(messageModel.reactions);

    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: 4, end: 4, top: 3, bottom: 3,
      ),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: AlignmentDirectional.topStart,
        child: Wrap(
          spacing: 5,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final reaction in orderedReactions)
              Material(
                key: ValueKey<String>('reaction-${reaction.emoji}'),
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: onReact == null ||
                          !reactionPolicy.canReact ||
                          (!reactionPolicy.allows(reaction.emoji) && !reaction.reacted) ||
                          int.tryParse(messageModel.id ?? '') == null
                      ? null
                      : () => unawaited(onReact!(reaction.emoji)),
                  onLongPress: onReactionDetails,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    constraints: const BoxConstraints(minHeight: 28),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                          ? highlightedSurface
                          : reaction.reacted
                              ? selectedSurface
                              : capsuleSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                            ? themeColors.primaryAccent
                            : reaction.reacted
                                ? themeColors.primaryAccent.withOpacity(.88)
                                : themeColors.secondaryText.withOpacity(0.38),
                        width: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                            ? 1.5
                            : reaction.reacted ? 1.2 : 0.7,
                      ),
                      boxShadow: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                          ? <BoxShadow>[
                              BoxShadow(
                                color: themeColors.primaryAccent.withOpacity(0.22),
                                blurRadius: 10,
                                spreadRadius: 0.5,
                              ),
                            ]
                          : const <BoxShadow>[],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ZenoraAnimatedReactionIcon(
                          messageId: int.tryParse(messageModel.id ?? '') ?? 0,
                          emoji: reaction.emoji,
                          fontSize: 16,
                        ),
                        if (showCounter) ...[
                          const SizedBox(width: 4),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutBack,
                            switchOutCurve: Curves.easeIn,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: ScaleTransition(
                                scale: animation,
                                child: child,
                              ),
                            ),
                            child: Text(
                              _formatReactionCount(reaction.count),
                              key: ValueKey<int>(reaction.count),
                              style: TextStyle(
                                color: reaction.reacted
                                    ? themeColors.primaryAccent
                                    : themeColors.primaryText,
                                fontSize: 12,
                                fontWeight: reaction.reacted
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                        if (!identitiesHidden && reaction.avatars.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          _buildReactionAvatarStack(context, reaction),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String text = (messageModel.content?.toJson()['text'] ?? '').toString();
    final inlineRows = <List<Map<String, String>>>[];
    if (chat?.accountType == 'bot' && text.startsWith(':inline:')) {
      try {
        final decoded = jsonDecode(text.substring(':inline:'.length));
        if (decoded is Map && decoded['buttons'] is List) {
          for (final rawRow in decoded['buttons'] as List) {
            if (rawRow is! List) continue;
            final row = <Map<String, String>>[];
            for (final rawButton in rawRow) {
              if (rawButton is! Map) continue;
              final label = (rawButton['text'] ?? '').toString().trim();
              final data = (rawButton['data'] ?? '').toString();
              if (label.isEmpty || data.isEmpty) continue;
              row.add(<String, String>{'text': label, 'data': data});
            }
            if (row.isNotEmpty) inlineRows.add(row);
          }
          text = (decoded['text'] ?? '').toString();
        }
      } catch (error) {
        debugPrint('[Zenora StickerBot] invalid inline keyboard payload: $error');
      }
    }
    final isSystemMessage = messageModel.isAnnouncement ||
        messageModel.messageType == MessageType.announcement;

    if (isSystemMessage) {
      final body = text.trim();
      if (body.isEmpty) return const SizedBox.shrink();

      final canDeleteSystemMessage = canDeleteZenoraMessage(
        isOwnMessage: isCurrentUserAuthor,
        chatType: chat?.type,
        isSavedMessages: chat?.isSavedMessages ?? false,
        isRoomOwner: chat?.isOwner ?? false,
        canDeleteMessages: chat?.canDeleteMessages ?? false,
        isSiteAdmin: ref.read(userProvider)?.isAdmin ?? false,
      );

      void openSystemMessageMenuAt(Offset position) {
        if (!canDeleteSystemMessage) return;
        late OverlayEntry overlayEntry;
        overlayEntry = OverlayEntry(
          builder: (_) => FloatingMenuOverlay(
            anchorRect: Rect.fromCenter(
              center: position,
              width: 1,
              height: 1,
            ),
            isSentByMe: isCurrentUserAuthor,
            pinned: messageModel.isPinned,
            showDelete: true,
            showReply: false,
            showForward: false,
            showCopy: false,
            showPin: false,
            showEdit: false,
            onDismiss: () => overlayEntry.remove(),
            onReply: () => overlayEntry.remove(),
            onCopy: () => overlayEntry.remove(),
            onForward: () => overlayEntry.remove(),
            onPin: () => overlayEntry.remove(),
            onEdit: () => overlayEntry.remove(),
            onDelete: () {
              overlayEntry.remove();
              unawaited(() async {
                final scope = await showZenoraMessageDeleteDialog(
                  context: context,
                  messageCount: 1,
                  isPrivateChat: chat?.type == ChatType.private &&
                      chat?.isSavedMessages != true,
                  isSavedMessages: chat?.isSavedMessages == true,
                  counterpartName: chat?.title ?? 'this person',
                );
                if (scope == null || !context.mounted) return;

                final serverId = int.tryParse(messageModel.id ?? '') ?? 0;
                if (serverId <= 0) {
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text(
                          'This message is still syncing. Wait until it is sent before deleting.',
                        ),
                      ),
                    );
                  return;
                }

                try {
                  await ref
                      .read(chattingControllerProvider)
                      .deleteMessages(
                        roomId: chatId,
                        messages: <MessageModel>[messageModel],
                        deleteScope: scope,
                      );
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Could not delete message. Please try again.',
                        ),
                      ),
                    );
                  }
                  debugPrint('Delete system message failed: $error');
                }
              }());
            },
          ),
        );
        Overlay.of(context).insert(overlayEntry);
      }

      Offset? systemTapPosition;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) =>
            systemTapPosition = details.globalPosition,
        onTap: () => openSystemMessageMenuAt(
          systemTapPosition ?? Offset.zero,
        ),
        onLongPressStart: (details) =>
            openSystemMessageMenuAt(details.globalPosition),
        onSecondaryTapUp: (details) =>
            openSystemMessageMenuAt(details.globalPosition),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ZenoraThemeColors.of(context).incomingReplySurface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  body,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).incomingText,
                    fontSize: 13,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final keyValue = (key as ValueKey).value;
    final canDeleteMessage = canDeleteZenoraMessage(
      isOwnMessage: isCurrentUserAuthor,
      chatType: chat?.type,
      isSavedMessages: chat?.isSavedMessages ?? false,
      isRoomOwner: chat?.isOwner ?? false,
      canDeleteMessages: chat?.canDeleteMessages ?? false,
      isSiteAdmin: ref.read(userProvider)?.isAdmin ?? false,
    );
    bool isPinned = messageModel.isPinned;
    bool isEdited = messageModel.isEdited;
    bool isForwarded = messageModel.isForward ||
        messageModel.forwardedFromMessageId > 0 ||
        messageModel.forwardOrigin != null;
    final forwardOrigin = messageModel.forwardOrigin;
    final forwardName = (forwardOrigin?.name ??
            messageModel.forwardedFromName ??
            '')
        .trim();
    final canOpenForwardSource =
        messageModel.forwardedFromMessageId > 0 &&
        messageModel.forwardedFromSourceRoomId > 0 &&
        (forwardOrigin?.canOpen ?? true);
    final themeColors = ZenoraThemeColors.of(context);
    final metadataColor = isSentByMe
        ? themeColors.outgoingMetadata
        : themeColors.incomingMetadata;
    final bubbleTextColor = isSentByMe
        ? themeColors.outgoingBubbleText
        : themeColors.incomingText;
    Alignment messageAlignment =
        isSentByMe ? Alignment.centerRight : Alignment.centerLeft;
    IconData messageState = getMessageStateIcon(messageModel);
    final videoContent = messageModel.content;
    final bool isVideoNote =
        messageModel.messageContentType == MessageContentType.video &&
        videoContent is VideoContent &&
        videoContent.isVideoNote;
    final bool isTextMessage =
        messageModel.messageContentType == MessageContentType.text ||
            messageModel.messageContentType == MessageContentType.link;
    final bool isStandaloneEmojiMessage =
        isTextMessage && isSingleEmojiMessageText(text);
    bool noBackGround =
        messageModel.messageContentType == MessageContentType.sticker ||
            messageModel.messageContentType == MessageContentType.emoji ||
            isVideoNote ||
            isStandaloneEmojiMessage;
    bool mediaMessage =
        messageModel.messageContentType == MessageContentType.audio ||
            messageModel.messageContentType == MessageContentType.image ||
            messageModel.messageContentType == MessageContentType.video ||
            messageModel.messageContentType == MessageContentType.GIF;

    final bool isVisualMediaMessage =
        messageModel.messageContentType == MessageContentType.image ||
        (messageModel.messageContentType == MessageContentType.video &&
            !(messageModel.content is VideoContent &&
                (messageModel.content as VideoContent).isVideoNote)) ||
        messageModel.messageContentType == MessageContentType.GIF ||
        messageModel.messageContentType == MessageContentType.sticker;
    final bool isVoiceMessage =
        messageModel.messageContentType == MessageContentType.audio &&
        messageModel.content is AudioContent &&
        (messageModel.content as AudioContent).isMusic != true;
    final String mediaCaption = messageModel.content is ImageContent
        ? ((messageModel.content as ImageContent).caption ?? '')
        : messageModel.content is VideoContent
            ? ((messageModel.content as VideoContent).caption ?? '')
            : '';
    final bool showMediaStatusOverlay = !isForwarded &&
        (isVisualMediaMessage || isVoiceMessage) &&
        mediaCaption.trim().isEmpty &&
        messageModel.reactions.isEmpty;

    final bubbleGroupPosition = noBackGround
        ? ZenoraMessageGroupPosition.single
        : groupPosition;
    final isBubbleGroupStart =
        bubbleGroupPosition == ZenoraMessageGroupPosition.single ||
            bubbleGroupPosition == ZenoraMessageGroupPosition.first;
    final isBubbleGroupEnd =
        bubbleGroupPosition == ZenoraMessageGroupPosition.single ||
            bubbleGroupPosition == ZenoraMessageGroupPosition.last;
    final bubbleShape = isVideoNote
        ? const RoundedRectangleBorder(borderRadius: BorderRadius.zero)
        : ZenoraMessageBubbleBorder(
            isOutgoing: isSentByMe,
            position: bubbleGroupPosition,
            hasTail: !noBackGround && !mediaMessage,
          );
    final bubbleGradient =
        isSentByMe && !noBackGround ? themeColors.outgoingBubbleGradient : null;


    BuildContext? bubbleAnchorContext;
    Offset? tapPosition;

    final currentUser = ref.read(userProvider);
    final copyText = text.trim().isNotEmpty
        ? text.trim()
        : (messageModel.content?.getContent() ?? '').trim();
    final stickerName = (messageModel.content?.toJson()['stickerName'] ?? '')
        .toString()
        .trim();
    final isStickerMessage =
        messageModel.messageContentType == MessageContentType.sticker &&
            stickerName.isNotEmpty;
    final canEditMessage = chat != null &&
        !isForwarded &&
        messageModel.messageContentType != MessageContentType.sticker &&
        canEditZenoraMessage(
          isOwnMessage: isCurrentUserAuthor,
          chatType: chat!.type,
          isSavedMessages: chat!.isSavedMessages,
          isSiteAdmin: currentUser?.isAdmin ?? false,
          isRoomOwner: chat!.isOwner,
          canEditMessages: chat!.canEditMessages,
        );
    final canPinMessage = chat != null &&
        (int.tryParse(messageModel.id ?? '') ?? 0) > 0 &&
        canPinZenoraMessage(
          chatType: chat!.type,
          isSiteAdmin: currentUser?.isAdmin ?? false,
          isRoomOwner: chat!.isOwner,
          canPinMessages: chat!.canPinMessages,
        );
    final canViewSenderProfile = !isCurrentUserAuthor &&
        chat?.type != ChatType.channel &&
        (int.tryParse(messageModel.senderId) ?? 0) > 0;
    final canStartPrivateChat = !isCurrentUserAuthor &&
        chat?.type == ChatType.group &&
        (int.tryParse(messageModel.senderId) ?? 0) > 0;

    void showMenuNotice(String message, {bool isError = false}) {
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            behavior: SnackBarBehavior.floating,
            backgroundColor: isError ? const Color(0xFF9B3535) : null,
          ),
        );
    }

    Future<String> resolveMessageMediaPath() async {
      String? localPath;
      String? rawUrl;
      String? fileName;
      String? storedName;
      int uploadId = 0;

      final content = messageModel.content;
      if (content is ImageContent) {
        localPath = content.filePath;
        rawUrl = content.downloadUrl ?? content.mediaUrl;
        fileName = content.fileName;
        uploadId = content.uploadId ?? 0;
      } else if (content is VideoContent) {
        localPath = content.filePath;
        rawUrl = content.downloadUrl ?? content.mediaUrl;
        fileName = content.fileName;
        storedName = content.storedName;
        uploadId = content.uploadId ?? 0;
      } else {
        throw StateError('This message does not contain a gallery item.');
      }

      final suppliedPath = (localPath ?? '').trim();
      if (suppliedPath.isNotEmpty) {
        final file = File(suppliedPath);
        if (await file.exists() && await file.length() > 0) {
          return file.path;
        }
      }

      final client = ZenoraApiClient.instance;
      var protectedUrl = '';
      final raw = (rawUrl ?? '').trim();
      if (raw.isNotEmpty) {
        final resolved = client.resolvePublicUrl(raw);
        final uri = Uri.tryParse(resolved);
        protectedUrl = uri != null &&
                uri.path.endsWith('/media_download.php')
            ? resolved
            : client.mediaDownloadUrlFromPublicUrl(raw);
      }
      if (protectedUrl.isEmpty && (storedName ?? '').trim().isNotEmpty) {
        protectedUrl = client.mediaDownloadUrl(storedName);
      }
      if (protectedUrl.isEmpty) {
        throw StateError('The media download URL is unavailable.');
      }

      final safeName = (fileName ?? '').trim().isNotEmpty
          ? fileName!.trim().split('/').last
          : 'zenora-media-${messageModel.id ?? messageModel.localId}';
      final safeRoom = chatId.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
      final safeMessage = (messageModel.id ?? messageModel.localId)
          .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
      return ZenoraMediaTransferManager.instance.download(
        url: protectedUrl,
        fileName: safeName,
        cacheKey:
            'gallery-$safeRoom-$safeMessage-${uploadId > 0 ? uploadId : 0}',
      );
    }

    Future<void> saveMessageMediaToGallery() async {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth && !permission.hasAccess) {
        throw StateError('Allow Zenora chat to access your gallery and try again.');
      }
      final path = await resolveMessageMediaPath();
      final content = messageModel.content;
      final rawFileName = content is ImageContent
          ? content.fileName
          : content is VideoContent
              ? content.fileName
              : null;
      final fileName = (rawFileName ?? '').trim().isNotEmpty
          ? rawFileName!.trim().split('/').last
          : 'Zenora media';
      AssetEntity? saved;
      if (content is ImageContent) {
        saved = await PhotoManager.editor.saveImageWithPath(
          path,
          title: fileName,
        );
      } else if (content is VideoContent) {
        saved = await PhotoManager.editor.saveVideo(
          File(path),
          title: fileName,
        );
      }
      if (saved == null) {
        throw StateError('The media could not be saved to your gallery.');
      }
    }

    Future<String> resolveMessageDocumentPath() async {
      final rawContent = messageModel.content;
      final data = rawContent?.toJson() ?? <String, dynamic>{};
      final document = rawContent is DocumentContent
          ? rawContent
          : DocumentContent(
              filePath: data['filePath']?.toString(),
              fileName: data['fileName']?.toString(),
              mediaUrl: (data['fileUrl'] ?? data['mediaUrl'])?.toString(),
              downloadUrl: data['downloadUrl']?.toString(),
              storedName: data['storedName']?.toString(),
              mime: data['mime']?.toString(),
              sizeBytes: (data['sizeBytes'] as num?)?.toInt(),
            );

      final localPath = (document.filePath ?? '').trim();
      if (localPath.isNotEmpty) {
        final localFile = File(localPath);
        if (await localFile.exists() && await localFile.length() > 0) {
          return localFile.path;
        }
      }

      final client = ZenoraApiClient.instance;
      final rawUrl = (document.downloadUrl ?? document.mediaUrl ?? '').trim();
      var protectedUrl = '';
      if (rawUrl.isNotEmpty) {
        final resolved = client.resolvePublicUrl(rawUrl);
        final uri = Uri.tryParse(resolved);
        protectedUrl = uri != null && uri.path.endsWith('/media_download.php')
            ? resolved
            : client.mediaDownloadUrlFromPublicUrl(rawUrl);
      }
      if (protectedUrl.isEmpty && (document.storedName ?? '').trim().isNotEmpty) {
        protectedUrl = client.mediaDownloadUrl(document.storedName);
      }
      if (protectedUrl.isEmpty) {
        throw StateError('The file download link is unavailable.');
      }

      final rawFileName = (document.fileName ?? '').trim();
      final fileName = rawFileName.isNotEmpty
          ? rawFileName.split('/').last
          : (document.storedName ?? '').split('/').last;
      final messageKey = (messageModel.id ?? messageModel.localId).trim();
      return ZenoraMediaTransferManager.instance.download(
        url: protectedUrl,
        fileName: fileName.isNotEmpty ? fileName : 'Zenora-file',
        // Share the document bubble cache key so an existing or in-flight
        // download is reused instead of transferring the same file twice.
        cacheKey: 'document_${chatId}:$messageKey',
      );
    }

    Future<void> saveMessageDocumentToDownloads() async {
      final rawContent = messageModel.content;
      final data = rawContent?.toJson() ?? <String, dynamic>{};
      final document = rawContent is DocumentContent
          ? rawContent
          : DocumentContent(
              fileName: data['fileName']?.toString(),
              mime: data['mime']?.toString(),
            );
      final path = await resolveMessageDocumentPath();
      final rawFileName = (document.fileName ?? '').trim();
      final fileName = rawFileName.isNotEmpty
          ? rawFileName.split('/').last
          : path.split('/').last;
      await ZenoraDownloadsExportService.instance.saveFile(
        filePath: path,
        fileName: fileName,
        mimeType: document.mime,
      );
    }

    Future<void> saveMessageToSavedMessages() async {
      final controller = ref.read(chattingControllerProvider);
      final savedChat = await controller.ensureSavedMessagesChat();
      final targetId = (savedChat?.id ?? '').trim();
      if (targetId.isEmpty || targetId == chatId) {
        throw StateError('Saved Messages is not available.');
      }
      await controller.forwardMessages(
        sourceRoomId: chatId,
        targetRoomId: targetId,
        messages: <MessageModel>[messageModel],
      );
    }

    Future<void> toggleStickerFavorite() async {
      final repository = StickerRepository();
      final catalog = await repository.loadCatalog();
      final favorites = List<String>.from(catalog.preferences.favorites);
      if (favorites.contains(stickerName)) {
        favorites.remove(stickerName);
      } else {
        favorites.insert(0, stickerName);
      }
      await repository.savePreferences(
        catalog.preferences.copyWith(favorites: favorites),
      );
    }

    Future<void> openSenderPrivateChat() async {
      final sender = await ref
          .read(chatsViewModelProvider.notifier)
          .getUser(messageModel.senderId);
      if (sender == null) throw StateError('The sender profile is unavailable.');
      final signedInUserId = (ref.read(userProvider)?.id ?? '').trim();
      if (signedInUserId.isEmpty) {
        throw StateError('Your account session is unavailable.');
      }
      final opened = await ref.read(homeRemoteRepositoryProvider).openDirectChat(
            currentUserId: signedInUserId,
            otherUser: sender,
          );
      final chats = ref.read(chatsViewModelProvider.notifier);
      final existing = chats.getChatById(opened.id ?? '');
      final targetChat = existing ?? opened;
      if (existing == null) chats.addChat(opened);
      if (!context.mounted) return;
      context.push(
        Routes.chatScreen,
        extra: <dynamic>[targetChat, const <MessageModel>[]],
      );
    }

    void openMessageMenuAt(Offset position) {
      if (onTapOverride != null) {
        onTapOverride!();
        return;
      }
      if (onPress != null) {
        onLongPress(messageModel);
        return;
      }
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      final anchorRect = Rect.fromCenter(
        center: position,
        width: 1,
        height: 1,
      );
      late OverlayEntry overlayEntry;
      overlayEntry = OverlayEntry(
        builder: (_) => FloatingMenuOverlay(
          anchorRect: anchorRect,
          isSentByMe: isCurrentUserAuthor,
          showDelete: canDeleteMessage,
          showPin: canPinMessage,
          showEdit: canEditMessage,
          stickerFavorite: null,
          onSelectMessage: () {
            overlayEntry.remove();
            onLongPress(messageModel);
          },
          quickReactions: reactionPolicy.enabled &&
                  reactionPolicy.canReact &&
                  messageModel.id != null &&
                  onReact != null
              ? reactionPolicy.quickReactionEmojis
              : const <String>[],
          onQuickReact: (emoji) {
            overlayEntry.remove();
            if (reactionPolicy.allows(emoji)) {
              unawaited(onReact!(emoji));
            }
          },
          onMoreReactions: reactionPolicy.enabled &&
                  reactionPolicy.canReact &&
                  onReact != null
              ? () {
                  overlayEntry.remove();
                  unawaited(_openReactionPicker(context));
                }
              : null,
          onDismiss: () => overlayEntry.remove(),
          onReply: () {
            overlayEntry.remove();
            onReply(messageModel);
          },
          onCopy: () {
            overlayEntry.remove();
            if (copyText.isNotEmpty) {
              Clipboard.setData(ClipboardData(text: copyText));
              showMenuNotice('Message copied.');
            }
          },
          onSaveToSavedMessages:
              chat?.isSavedMessages != true &&
                      (int.tryParse(messageModel.id ?? '') ?? 0) > 0
                  ? () {
            overlayEntry.remove();
            unawaited(() async {
              try {
                await saveMessageToSavedMessages();
                showMenuNotice('Saved to Saved Messages.');
              } catch (error) {
                showMenuNotice(
                  'Could not save this message. Please try again.',
                  isError: true,
                );
                debugPrint('Save message to Saved Messages failed: $error');
              }
            }());
                  }
                  : null,
          onSaveToGallery: messageModel.content is ImageContent ||
                  messageModel.content is VideoContent
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await saveMessageMediaToGallery();
                      showMenuNotice('Saved to Gallery.');
                    } catch (error) {
                      showMenuNotice(
                        error is StateError
                            ? error.message.toString()
                            : 'Could not save this media to your gallery.',
                        isError: true,
                      );
                      debugPrint('Save message media to gallery failed: $error');
                    }
                  }());
                }
              : null,
          onSaveToDownloads:
              messageModel.messageContentType == MessageContentType.file
                  ? () {
                      overlayEntry.remove();
                      unawaited(() async {
                        try {
                          await saveMessageDocumentToDownloads();
                          showMenuNotice('Saved to Downloads.');
                        } catch (error) {
                          showMenuNotice(
                            error is StateError
                                ? error.message.toString()
                                : 'Could not save this file to Downloads.',
                            isError: true,
                          );
                          debugPrint('Save message file to Downloads failed: $error');
                        }
                      }());
                    }
                  : null,
          onSaveMusic: messageModel.content is AudioContent &&
                  (messageModel.content as AudioContent).isMusic == true
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      final audio = messageModel.content as AudioContent;
                      final track = ZenoraMusicTrack.fromMessage(
                        roomId: chatId,
                        messageId: messageModel.id ?? messageModel.localId,
                        content: audio,
                      );
                      await ZenoraMusicExportService.instance.saveTrack(track);
                      showMenuNotice('Music saved to your device.');
                    } catch (error) {
                      showMenuNotice(
                        'Could not save this music. Please try again.',
                        isError: true,
                      );
                      debugPrint('Save message music failed: $error');
                    }
                  }());
                }
              : null,
          onToggleFavoriteSticker: isStickerMessage
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await toggleStickerFavorite();
                      showMenuNotice(
                        'Sticker favorites updated.',
                      );
                    } catch (error) {
                      showMenuNotice(
                        'Could not update sticker favorites.',
                        isError: true,
                      );
                      debugPrint('Toggle sticker favorite failed: $error');
                    }
                  }());
                }
              : null,
          onViewProfile: canViewSenderProfile
              ? () {
                  overlayEntry.remove();
                  context.push(
                    Routes.userProfile,
                    extra: messageModel.senderId,
                  );
                }
              : null,
          onStartPrivateChat: canStartPrivateChat
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await openSenderPrivateChat();
                    } catch (error) {
                      showMenuNotice(
                        'Could not open a private conversation.',
                        isError: true,
                      );
                      debugPrint('Start private chat from message failed: $error');
                    }
                  }());
                }
              : null,
          onForward: () {
            overlayEntry.remove();
            unawaited(openForwardDestination(
              context: context,
              ref: ref,
              sourceRoomId: chatId,
              messages: <MessageModel>[messageModel],
            ));
          },
          onSaveGif: messageModel.content is GIFContent &&
                  ((messageModel.content as GIFContent).uploadId ?? 0) > 0
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await ZenoraApiClient.instance.saveGifToLibrary(
                        (messageModel.content as GIFContent).uploadId!,
                      );
                      showMenuNotice('GIF saved to your collection.');
                    } catch (error) {
                      showMenuNotice(
                        'Could not save this GIF. Please try again.',
                        isError: true,
                      );
                      debugPrint('GIF save from message failed: $error');
                    }
                  }());
                }
              : null,
          onPin: () {
            overlayEntry.remove();
            onPin(messageModel);
          },
          onEdit: () {
            overlayEntry.remove();
            onEdit(messageModel);
          },
          onDelete: () {
            overlayEntry.remove();
            unawaited(() async {
              final scope = await showZenoraMessageDeleteDialog(
                context: context,
                messageCount: 1,
                isPrivateChat: chat?.type == ChatType.private &&
                    chat?.isSavedMessages != true,
                isSavedMessages: chat?.isSavedMessages == true,
                counterpartName: chat?.title ?? 'this person',
              );
              if (scope == null || !context.mounted) return;

              final serverId = int.tryParse(messageModel.id ?? '') ?? 0;
              if (serverId <= 0) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text(
                        'This message is still syncing. Wait until it is sent before deleting.',
                      ),
                    ),
                  );
                return;
              }

              try {
                await ref
                    .read(chattingControllerProvider)
                    .deleteMessages(
                      roomId: chatId,
                      messages: <MessageModel>[messageModel],
                      deleteScope: scope,
                    );
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Could not delete message. Please try again.',
                      ),
                    ),
                  );
                }
                debugPrint('Delete message failed: $error');
              }
            }());
          },
          pinned: messageModel.isPinned,
          showCopy: copyText.isNotEmpty,
          showGroupReaders: chat?.type == ChatType.group &&
              isSentByMe &&
              (int.tryParse(messageModel.id ?? '') ?? 0) > 0,
          readByCount: messageModel.readByCount,
          onViewReaders: () {
            overlayEntry.remove();
            unawaited(_showGroupMessageReaders(
              context,
              roomId: int.tryParse(chatId) ?? 0,
              messageId: int.tryParse(messageModel.id ?? '') ?? 0,
              readByCount: messageModel.readByCount,
            ));
          },
        ),
      );
      Overlay.of(context).insert(overlayEntry);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) => tapPosition = details.globalPosition,
      onDoubleTap: onPress == null &&
              reactionPolicy.canReact &&
              reactionPolicy.allows('❤️') &&
              onReact != null &&
              int.tryParse(messageModel.id ?? '') != null
          ? () => unawaited(onReact!('❤️'))
          : null,
      onSecondaryTapUp: (details) =>
          openMessageMenuAt(details.globalPosition),
      onLongPressStart: selectionGestureManagedByParent
          ? null
          : (details) {
              if (onPress != null) {
                onLongPress(messageModel);
              } else {
                openMessageMenuAt(details.globalPosition);
              }
            },
      onTap: onTapOverride ??
          (onPress == null
              ? () {
                  final fallbackPosition = bubbleAnchorContext == null
                      ? Offset.zero
                      : () {
                          final renderObject =
                              bubbleAnchorContext!.findRenderObject();
                          return renderObject is RenderBox &&
                                  renderObject.hasSize
                              ? renderObject.localToGlobal(
                                  renderObject.size.center(Offset.zero),
                                )
                              : Offset.zero;
                        }();
                  openMessageMenuAt(tapPosition ?? fallbackPosition);
                }
              : () => onLongPress(messageModel)),
      child: Align(
        alignment: messageAlignment,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              isSentByMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [

            Container(
          margin: EdgeInsets.only(
            top: isBubbleGroupStart ? 2 : 0,
            bottom: isBubbleGroupEnd ? 2 : 0,
          ),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75,
          ),
          key: ValueKey<String>(
            // Keep the media subtree mounted when an optimistic local message
            // receives its server ID, so a playing GIF does not restart.
            'message-bubble-$chatId-${messageModel.localId.isNotEmpty ? messageModel.localId : (messageModel.id ?? keyValue.toString())}',
          ),
          child: ZenoraSwipeToReplyBubble(
            child: ZenoraMessageBubbleSurface(
            color: !isSentByMe && !noBackGround ? themeColors.incomingBubble : null,
            gradient: bubbleGradient,
            repaint: bubbleRepaint,
            shape: bubbleShape,
            child: Padding(
              padding: isVideoNote
                  ? EdgeInsets.zero
                  : EdgeInsets.symmetric(
                      horizontal: mediaMessage ? 3 : 12,
                      vertical: mediaMessage ? 3 : 7,
                    ),
              child: Builder(
                builder: (bubbleContext) {
              bubbleAnchorContext = bubbleContext;
              final showChannelComments = showExtention &&
                  chat?.type == ChatType.channel &&
                  messageModel.parentMessage == null &&
                  !isForwarded &&
                  messageModel.channelCommentsGroupRoomId > 0 &&
                  messageModel.channelCommentsRootMessageId > 0;
              // Text messages need one shared intrinsic content width so the
              // sender heading and bidi body align against the real bubble edges.
              // Other message types keep their previous shrink-wrap behavior.
              final Widget nonForwardedMetadata =
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isPinned) ...[
                            Transform.rotate(
                              angle: 45 * (3.141592653589793 / 180),
                              child: Icon(
                                Icons.push_pin_rounded,
                                size: 12,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          if (isEdited) ...[
                            Text(
                              "edited",
                              style: TextStyle(
                                fontSize: 11,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          if (chat?.type == ChatType.channel ||
                              messageModel.viewCount > 0) ...[
                            Icon(
                              Icons.remove_red_eye_outlined,
                              size: 12,
                              color: metadataColor,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              messageModel.viewCount.toString(),
                              style: TextStyle(
                                fontSize: 10,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            key: ValueKey(
                              '$keyValue${MessageKeys.messageTimePostfix.value}',
                            ),
                            formatTimestamp(messageModel.timestamp),
                            style: TextStyle(
                              fontSize: 11,
                              color: metadataColor,
                            ),
                          ),
                          if (isSentByMe) ...[
                            const SizedBox(width: 4),
                            Icon(
                              key: ValueKey(
                                '$keyValue${MessageKeys.messageStatusPostfix.value}',
                              ),
                              messageState,
                              size: 12,
                              color: messageModel.hasReadReceipt
                                  ? const Color(0xFF4DA3FF)
                                  : metadataColor,
                            ),
                          ],
                        ],
                      ),
                    );
              final bubbleColumn = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: (isForwarded || isTextMessage)
                    ? CrossAxisAlignment.stretch
                    : showInfo && !isSentByMe
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.end,
                children: [
                  if (!isTextMessage &&
                      !mediaMessage &&
                      messageModel.messageContentType != MessageContentType.sticker &&
                      !isVideoNote)
                    IntrinsicWidth(
                      child: SenderNameWidget(
                        keyValue,
                        nameColor,
                        showInfo: showInfo,
                        isSentByMe: isSentByMe,
                        userId: messageModel.senderId,
                        senderDisplayName:
                            messageModel.searchSenderDisplayName,
                        physicalLeftAlignment: true,
                        isGroup: chat?.type == ChatType.group &&
                            !messageModel.isChannelGroupMirror,
                        isChannelGroupMirror:
                            messageModel.isChannelGroupMirror,
                        roomId: int.tryParse(chatId) ?? 0,
                      ),
                    ),
                  if (isForwarded)
                    Align(
                      key: ValueKey<String>(
                        'forward-header-$chatId-${messageModel.id ?? messageModel.localId}',
                      ),
                      alignment: Alignment.centerLeft,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: canOpenForwardSource
                              ? () => unawaited(openForwardSourceMessage(
                                    context: context,
                                    ref: ref,
                                    message: messageModel,
                                  ))
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  FontAwesomeIcons.share,
                                  size: 12,
                                  color: metadataColor,
                                ),
                                const SizedBox(width: 6),
                                FutureBuilder<Uint8List?>(
                                  future: forwardOrigin != null &&
                                          forwardOrigin.avatarPath.isNotEmpty
                                      ? ZenoraApiClient.instance.downloadAvatarBytes(
                                          forwardOrigin.avatarPath,
                                        )
                                      : null,
                                  builder: (context, snapshot) {
                                    final bytes = snapshot.data;
                                    final initial = forwardName.isNotEmpty
                                        ? forwardName.substring(0, 1).toUpperCase()
                                        : '?';
                                    return CircleAvatar(
                                      radius: 12,
                                      backgroundColor: themeColors.incomingBubble,
                                      backgroundImage: bytes != null
                                          ? MemoryImage(bytes)
                                          : null,
                                      child: bytes == null
                                          ? Text(
                                              initial,
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: bubbleTextColor,
                                              ),
                                            )
                                          : null,
                                    );
                                  },
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  fit: FlexFit.loose,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Forwarded from',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: metadataColor,
                                          height: 1.1,
                                        ),
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            fit: FlexFit.loose,
                                            child: Text(
                                              forwardName.isEmpty ? 'Unknown' : forwardName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: bubbleTextColor,
                                                height: 1.2,
                                              ),
                                            ),
                                          ),
                                          if (forwardOrigin?.isVerified == true) ...[
                                            const SizedBox(width: 3),
                                            Icon(
                                              Icons.verified_rounded,
                                              size: 12,
                                              color: Theme.of(context).colorScheme.primary,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (canOpenForwardSource)
                                  Icon(
                                    Icons.north_west_rounded,
                                    size: 12,
                                    color: metadataColor,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (!isTextMessage &&
                      (parentMessage != null ||
                          messageModel.replyPreview?.isNotEmpty == true))
                    ParentMessage(
                      parentMessage: parentMessage,
                      replyPreview: messageModel.replyPreview,
                      onTap: _replyPreviewTap(),
                      accentColor: _replyPreviewAccentColor(),
                      useIdentityAccent: _useReplyPreviewIdentityAccent,
                      isOutgoing: isSentByMe,
                    ),
                  Builder(
                    builder: (mediaContext) {
                      final media = _createMessageTile(
                        mediaContext,
                        messageModel.messageContentType,
                        keyValue,
                        ref,
                        messageModel.isAppropriate
                            ? text
                            : 'This message has inappropriate content.',
                      );
                      if (!isVisualMediaMessage) return media;
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          children: [
                            media,
                            if (showMediaStatusOverlay)
                              PositionedDirectional(
                                end: 6,
                                bottom: 6,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(.48),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isPinned) ...[
                                          Transform.rotate(
                                            angle: 45 * (3.141592653589793 / 180),
                                            child: const Icon(Icons.push_pin_rounded, size: 11, color: Colors.white),
                                          ),
                                          const SizedBox(width: 3),
                                        ],
                                        if (isEdited) ...[
                                          const Text(
                                            'edited',
                                            style: TextStyle(color: Colors.white70, fontSize: 9),
                                          ),
                                          const SizedBox(width: 3),
                                        ],
                                        if (chat?.type == ChatType.channel || messageModel.viewCount > 0) ...[
                                          const Icon(Icons.remove_red_eye_outlined, size: 11, color: Colors.white),
                                          const SizedBox(width: 2),
                                          Text(
                                            messageModel.viewCount.toString(),
                                            style: const TextStyle(color: Colors.white, fontSize: 9),
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          formatTimestamp(messageModel.timestamp),
                                          style: const TextStyle(color: Colors.white, fontSize: 10),
                                        ),
                                        if (isSentByMe) ...[
                                          const SizedBox(width: 4),
                                          Icon(
                                            messageState,
                                            size: 12,
                                            color: messageModel.hasReadReceipt
                                                ? const Color(0xFF4DA3FF)
                                                : Colors.white,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (isTextMessage && !isForwarded)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _buildReactionBar(context),
                    )
                  else
                    _buildReactionBar(context),
                  if (reactionPolicy.enabled &&
                      messageModel.reactions.isNotEmpty &&
                      int.tryParse(messageModel.id ?? '') != null)
                    const SizedBox(height: 18),
                  if (isForwarded)
                    Align(
                      alignment: Alignment.centerRight,
                      child:
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isPinned) ...[
                              Transform.rotate(
                                angle: 45 * (3.141592653589793 / 180),
                                child: Icon(
                                 Icons.push_pin_rounded,
                                 size: 12,
                                 color: metadataColor,
                               ),
                              ),
                              const SizedBox(width: 2),
                            ],
                            if (isEdited) ...[
                              Text(
                                "edited",
                                style: TextStyle(
                                  fontSize: 11,
                                  color: metadataColor,
                                ),
                              ),
                              const SizedBox(width: 2),
                            ],
                            if (chat?.type == ChatType.channel ||
                                messageModel.viewCount > 0) ...[
                              Icon(Icons.remove_red_eye_outlined,
                                size: 12,
                                color: metadataColor,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                messageModel.viewCount.toString(),
                                style: TextStyle(fontSize: 10, color: metadataColor,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              key: ValueKey(
                                '$keyValue${MessageKeys.messageTimePostfix.value}',
                              ),
                              formatTimestamp(messageModel.timestamp),
                              style: TextStyle(
                                fontSize: 11,
                                color: metadataColor,
                              ),
                            ),
                            if (isSentByMe) ...[
                              const SizedBox(width: 4),
                              Icon(
                                key: ValueKey(
                                  '$keyValue${MessageKeys.messageStatusPostfix.value}',
                                ),
                                messageState,
                                size: 12,
                                color: messageModel.hasReadReceipt
                                    ? const Color(0xFF4DA3FF)
                                    : metadataColor,
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else if (isTextMessage)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: nonForwardedMetadata,
                    )
                  else if (!showMediaStatusOverlay)
                    nonForwardedMetadata,
                  if (showChannelComments)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AnnouncementExtenstion(
                        key: ValueKey<String>(
                          'channel-comments-$chatId-${messageModel.id ?? messageModel.localId}',
                        ),
                        isSentByMe: isSentByMe,
                        message: messageModel,
                        thread: thread,
                        chatId: chatId,
                        chatModel: chat,
                      ),
                    ),
                ],
              );
              return (isForwarded || isTextMessage)
                  ? IntrinsicWidth(child: bubbleColumn)
                  : bubbleColumn;
                },
              ),
            ),
          ),
          ),
        ),
            if (inlineRows.isNotEmpty &&
                chat?.accountType == 'bot' &&
                (int.tryParse(chatId) ?? 0) > 0 &&
                (int.tryParse(messageModel.id ?? '') ?? 0) > 0)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  top: 3,
                  start: 2,
                  end: 2,
                  bottom: 3,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.75,
                  ),
                  child: StickerBotInlineKeyboard(
                    rows: inlineRows,
                    onPressed: (data) async {
                      await ZenoraApiClient.instance.stickerBotCallback(
                        roomId: int.parse(chatId),
                        messageId: int.parse(messageModel.id!),
                        data: data,
                      );
                      await ref
                          .read(chattingControllerProvider)
                          .syncNewMessages(
                            chatId: chatId,
                            forceRefresh: true,
                          );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _createMessageTile(
      BuildContext context, MessageContentType contentType, keyValue, ref, String text) {
    final bool isVoiceMessage =
        contentType == MessageContentType.audio &&
        messageModel.content is AudioContent &&
        (messageModel.content as AudioContent).isMusic != true;
    final bool isForwardedMessage = messageModel.isForward ||
        messageModel.forwardedFromMessageId > 0 ||
        messageModel.forwardOrigin != null;
    final bool showVoiceStatus = isVoiceMessage &&
        !isForwardedMessage &&
        !messageModel.isEdited &&
        chat?.type != ChatType.channel &&
        messageModel.viewCount == 0 &&
        messageModel.reactions.isEmpty;
    final IconData voiceMessageState = getMessageStateIcon(messageModel);

    switch (contentType) {
      case MessageContentType.text || MessageContentType.link:
        return textMessage(
          context,
          keyValue,
          ref,
          text,
        );
      case MessageContentType.image:
        final imageContent = messageModel.content;
        if (imageContent is ImageContent) {
          return ZenoraPhotoMessageWidget(
            content: imageContent,
            messageKey: messageModel.id ?? messageModel.localId,
            senderName: isSentByMe
                ? 'You'
                : messageModel.senderId,
            timestamp: messageModel.timestamp,
            roomId: int.tryParse(chatId) ?? 0,
            messageId: int.tryParse(messageModel.id ?? '') ?? 0,
            onDownloadTap: onDownloadTap,
            onMediaItemDownloaded: onMediaItemDownloaded,
            autoDownloadEligible: autoDownloadEligible,
            isUploading: imageContent.isUploading,
            uploadProgress: imageContent.uploadProgress,
            uploadFailed: imageContent.uploadFailed,
            uploadingMediaIndex: imageContent.uploadingMediaIndex,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelPhotoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryPhotoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onForward: () {
              unawaited(openForwardDestination(
                context: context,
                ref: ref,
                sourceRoomId: chatId,
                messages: <MessageModel>[messageModel],
              ));
            },
          );
        }
        return ImageMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: imageContent?.toJson()["filePath"],
          fileName: imageContent?.toJson()["fileName"],
          url: imageContent?.toJson()["imageUrl"],
          caption: imageContent?.toJson()["caption"],
        );
      case MessageContentType.video:
        final content = messageModel.content;
        if (content is VideoContent && content.isVideoNote) {
          final videoNoteMessageId = (messageModel.id ?? '').trim().isNotEmpty
              ? messageModel.id!.trim()
              : messageModel.localId.trim();
          return VideoNotePlayerWidget(
            filePath: content.filePath,
            fileName: content.fileName,
            downloadUrl: content.downloadUrl,
            thumbnailUrl: content.thumbnailUrl,
            duration: content.duration,
            caption: content.caption,
            messageKey: '$chatId:$videoNoteMessageId',
            roomId: chatId,
            messageId: videoNoteMessageId,
            uploadId: content.uploadId ?? 0,
            sizeBytes: content.sizeBytes ?? 0,
            autoDownloadEligible: autoDownloadEligible,
            isUploading: content.isUploading,
            uploadProgress: content.uploadProgress,
            uploadFailed: content.uploadFailed,
            uploadError: content.uploadError,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVideoNoteUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVideoNoteUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onDownloadTap: onDownloadTap,
          );
        }
        if (content is VideoContent) {
          return ZenoraVideoMessageWidget(
            content: content,
            messageKey: messageModel.id ?? messageModel.localId,
            roomId: int.tryParse(chatId) ?? 0,
            messageId: int.tryParse(messageModel.id ?? '') ?? 0,
            senderName: isSentByMe ? 'You' : messageModel.senderId,
            timestamp: messageModel.timestamp,
            onDownloadTap: onDownloadTap,
            onMediaDownloaded: onMediaItemDownloaded,
            autoDownloadEligible: autoDownloadEligible,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVideoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVideoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onForward: () {
              unawaited(openForwardDestination(
                context: context,
                ref: ref,
                sourceRoomId: chatId,
                messages: <MessageModel>[messageModel],
              ));
            },
          );
        }
        return VideoPlayerWidget(
          onDownloadTap: onDownloadTap,
          filePath: content?.toJson()["filePath"],
          fileName: content?.toJson()["fileName"],
          url: content?.toJson()["videoUrl"],
        );
      case MessageContentType.audio:
        final audioContent = messageModel.content;
        if (audioContent is AudioContent && audioContent.isMusic == true) {
          return ZenoraMusicMessageWidget(
            roomId: chatId,
            messageId: messageModel.id ?? messageModel.localId,
            isSentByMe: isSentByMe,
            autoDownloadEligible: autoDownloadEligible,
            uploadId: audioContent.uploadId ?? 0,
            highlightSelection: highlightedUploadId != null &&
                audioContent.uploadId == highlightedUploadId,
            title: audioContent.title ?? '',
            artist: audioContent.artist ?? '',
            album: audioContent.album ?? '',
            artworkUrl: audioContent.artworkUrl ?? '',
            artworkPath: audioContent.artworkPath,
            duration: audioContent.duration ?? 0,
            filePath: audioContent.filePath,
            fileName: audioContent.fileName ?? 'music.audio',
            downloadUrl: (audioContent.downloadUrl ?? '').trim().isNotEmpty
                ? audioContent.downloadUrl!
                : (audioContent.mediaUrl == null
                    ? ''
                    : ZenoraApiClient.instance.mediaDownloadUrlFromPublicUrl(
                        audioContent.mediaUrl)),
            mime: audioContent.mime ?? 'audio/mpeg',
            sizeBytes: audioContent.sizeBytes ?? 0,
            isUploading: audioContent.isUploading,
            uploadProgress: audioContent.uploadProgress,
            uploadFailed: audioContent.uploadFailed,
            uploadError: audioContent.uploadError,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVoiceMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVoiceMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onDownloadTap: onDownloadTap,
          );
        }
        final voiceMessageId = (messageModel.id ?? '').trim().isNotEmpty
            ? messageModel.id!.trim()
            : messageModel.localId.trim();
        return ZenoraVoiceMessageWidget(
          roomId: chatId,
          messageId: voiceMessageId,
          messageTimestamp: formatTimestamp(messageModel.timestamp),
          isPinned: messageModel.isPinned,
          isSentByMe: isSentByMe,
          autoDownloadEligible: autoDownloadEligible,
          messageState: voiceMessageState,
          hasReadReceipt: messageModel.hasReadReceipt,
          showMessageStatus: showVoiceStatus,
          duration: audioContent is AudioContent ? audioContent.duration : null,
          sizeBytes: audioContent is AudioContent ? (audioContent.sizeBytes ?? 0) : 0,
          filePath: audioContent?.toJson()["filePath"],
          fileName: audioContent?.toJson()["fileName"],
          url: audioContent is AudioContent ? audioContent.downloadUrl : null,
          isUploading: audioContent is AudioContent && audioContent.isUploading,
          uploadProgress: audioContent is AudioContent ? audioContent.uploadProgress : 0,
          uploadFailed: audioContent is AudioContent && audioContent.uploadFailed,
          uploadError: audioContent is AudioContent ? audioContent.uploadError : null,
          onCancelUpload: () => ref.read(chattingControllerProvider).cancelVoiceMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onRetryUpload: () => ref.read(chattingControllerProvider).retryVoiceMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onDownloadTap: onDownloadTap,
        );
      case MessageContentType.file:
        final document = messageModel.content is DocumentContent
            ? messageModel.content as DocumentContent
            : DocumentContent(
                filePath: messageModel.content?.toJson()['filePath']?.toString(),
                fileName: messageModel.content?.toJson()['fileName']?.toString(),
                mediaUrl: messageModel.content?.toJson()['fileUrl']?.toString(),
              );
        return DocumentMessageWidget(
          messageKey: '$chatId:${messageModel.id ?? messageModel.localId}',
          isSentByMe: isSentByMe,
          onDownloadTap: onDownloadTap,
          filePath: document.filePath,
          url: document.downloadUrl ?? document.mediaUrl,
          fileName: document.fileName,
          sizeBytes: document.sizeBytes,
          autoDownloadEligible: autoDownloadEligible,
          isUploading: document.isUploading,
          uploadProgress: document.uploadProgress,
          uploadFailed: document.uploadFailed,
          uploadError: document.uploadError,
          onCancelUpload: () => ref.read(chattingControllerProvider).cancelDocumentMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onRetryUpload: () => ref.read(chattingControllerProvider).retryDocumentMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          openOptions: () {},
        );
      case MessageContentType.sticker:
        return StickerMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: messageModel.content?.toJson()["filePath"],
          url: messageModel.content?.toJson()["stickerUrl"],
          stickerName: messageModel.content?.toJson()["stickerName"] ?? '',
          previewUrl: (messageModel.content is StickerContent
                  ? (messageModel.content as StickerContent).previewUrl
                  : null) ??
              stickerPreviewUrlFromMediaUrl(messageModel.content?.getMediaURL()),
          onOpenPack: () {
            final stickerName =
                (messageModel.content?.toJson()["stickerName"] ?? '').toString();
            if (stickerName.trim().isEmpty) return;
            unawaited(StickerPackSheet.show(
              context: context,
              stickerName: stickerName,
              onSendSticker: (selectedSticker) {
                return ref.read(chattingControllerProvider).sendStickerMessage(
                  chatId: chatId,
                  stickerName: selectedSticker,
                );
              },
            ));
          },
        );
      case MessageContentType.GIF:
        final gifContent = messageModel.content;
        if (gifContent is GIFContent) {
          return GifMessageWidget(
            filePath: gifContent.filePath,
            fileName: gifContent.fileName ?? 'GIF',
            url: gifContent.mediaUrl ?? '',
            mime: gifContent.mime ?? '',
            downloadUrl: gifContent.downloadUrl,
            thumbnailUrl: gifContent.thumbnailUrl,
            uploadId: gifContent.uploadId ?? 0,
            sizeBytes: gifContent.sizeBytes ?? 0,
            gifWidth: gifContent.gifWidth ?? 0,
            gifHeight: gifContent.gifHeight ?? 0,
            autoDownload: messageModel.id == null,
            autoDownloadEligible: autoDownloadEligible,
            onDownloaded: onDownloadTap,
          );
        }
        return const SizedBox.shrink();
      default:
        return const SizedBox.shrink();
    }
  }
}
), '')}K';
    }
    final value = count / 1000000;
    final digits = count < 10000000 ? 1 : 0;
    return '${value.toStringAsFixed(digits).replaceAll(RegExp(r'\\.0
    if (!reactionPolicy.enabled ||
        messageModel.reactions.isEmpty ||
        int.tryParse(messageModel.id ?? '') == null) {
      return const SizedBox.shrink();
    }
    final themeColors = ZenoraThemeColors.of(context);
    final identitiesHidden = chat?.type == ChatType.channel ||
        messageModel.reactionIdentitiesHidden;
    final showCounter = ZenoraReactionDisplayPolicy.showsCounter(chat?.type);
    final capsuleSurface = isSentByMe
        ? themeColors.outgoingReplySurface
        : themeColors.incomingReplySurface;
    final selectedSurface = Color.alphaBlend(
      themeColors.primaryAccent.withOpacity(.16),
      capsuleSurface,
    );
    final highlightedSurface = Color.alphaBlend(
      themeColors.primaryAccent.withOpacity(.24),
      capsuleSurface,
    );
    final orderedReactions =
        MessageReaction.sortedForDisplay(messageModel.reactions);

    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: 4, end: 4, top: 3, bottom: 3,
      ),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: AlignmentDirectional.topStart,
        child: Wrap(
          spacing: 5,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final reaction in orderedReactions)
              Material(
                key: ValueKey<String>('reaction-${reaction.emoji}'),
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: onReact == null ||
                          !reactionPolicy.canReact ||
                          (!reactionPolicy.allows(reaction.emoji) && !reaction.reacted) ||
                          int.tryParse(messageModel.id ?? '') == null
                      ? null
                      : () => unawaited(onReact!(reaction.emoji)),
                  onLongPress: onReactionDetails,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    constraints: const BoxConstraints(minHeight: 28),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                          ? highlightedSurface
                          : reaction.reacted
                              ? selectedSurface
                              : capsuleSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                            ? themeColors.primaryAccent
                            : reaction.reacted
                                ? themeColors.primaryAccent.withOpacity(.88)
                                : themeColors.secondaryText.withOpacity(0.38),
                        width: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                            ? 1.5
                            : reaction.reacted ? 1.2 : 0.7,
                      ),
                      boxShadow: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                          ? <BoxShadow>[
                              BoxShadow(
                                color: themeColors.primaryAccent.withOpacity(0.22),
                                blurRadius: 10,
                                spreadRadius: 0.5,
                              ),
                            ]
                          : const <BoxShadow>[],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ZenoraAnimatedReactionIcon(
                          messageId: int.tryParse(messageModel.id ?? '') ?? 0,
                          emoji: reaction.emoji,
                          fontSize: 16,
                        ),
                        if (showCounter) ...[
                          const SizedBox(width: 4),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutBack,
                            switchOutCurve: Curves.easeIn,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: ScaleTransition(
                                scale: animation,
                                child: child,
                              ),
                            ),
                            child: Text(
                              _formatReactionCount(reaction.count),
                              key: ValueKey<int>(reaction.count),
                              style: TextStyle(
                                color: reaction.reacted
                                    ? themeColors.primaryAccent
                                    : themeColors.primaryText,
                                fontSize: 12,
                                fontWeight: reaction.reacted
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                        if (!identitiesHidden && reaction.avatars.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          _buildReactionAvatarStack(context, reaction),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String text = (messageModel.content?.toJson()['text'] ?? '').toString();
    final inlineRows = <List<Map<String, String>>>[];
    if (chat?.accountType == 'bot' && text.startsWith(':inline:')) {
      try {
        final decoded = jsonDecode(text.substring(':inline:'.length));
        if (decoded is Map && decoded['buttons'] is List) {
          for (final rawRow in decoded['buttons'] as List) {
            if (rawRow is! List) continue;
            final row = <Map<String, String>>[];
            for (final rawButton in rawRow) {
              if (rawButton is! Map) continue;
              final label = (rawButton['text'] ?? '').toString().trim();
              final data = (rawButton['data'] ?? '').toString();
              if (label.isEmpty || data.isEmpty) continue;
              row.add(<String, String>{'text': label, 'data': data});
            }
            if (row.isNotEmpty) inlineRows.add(row);
          }
          text = (decoded['text'] ?? '').toString();
        }
      } catch (error) {
        debugPrint('[Zenora StickerBot] invalid inline keyboard payload: $error');
      }
    }
    final isSystemMessage = messageModel.isAnnouncement ||
        messageModel.messageType == MessageType.announcement;

    if (isSystemMessage) {
      final body = text.trim();
      if (body.isEmpty) return const SizedBox.shrink();

      final canDeleteSystemMessage = canDeleteZenoraMessage(
        isOwnMessage: isCurrentUserAuthor,
        chatType: chat?.type,
        isSavedMessages: chat?.isSavedMessages ?? false,
        isRoomOwner: chat?.isOwner ?? false,
        canDeleteMessages: chat?.canDeleteMessages ?? false,
        isSiteAdmin: ref.read(userProvider)?.isAdmin ?? false,
      );

      void openSystemMessageMenuAt(Offset position) {
        if (!canDeleteSystemMessage) return;
        late OverlayEntry overlayEntry;
        overlayEntry = OverlayEntry(
          builder: (_) => FloatingMenuOverlay(
            anchorRect: Rect.fromCenter(
              center: position,
              width: 1,
              height: 1,
            ),
            isSentByMe: isCurrentUserAuthor,
            pinned: messageModel.isPinned,
            showDelete: true,
            showReply: false,
            showForward: false,
            showCopy: false,
            showPin: false,
            showEdit: false,
            onDismiss: () => overlayEntry.remove(),
            onReply: () => overlayEntry.remove(),
            onCopy: () => overlayEntry.remove(),
            onForward: () => overlayEntry.remove(),
            onPin: () => overlayEntry.remove(),
            onEdit: () => overlayEntry.remove(),
            onDelete: () {
              overlayEntry.remove();
              unawaited(() async {
                final scope = await showZenoraMessageDeleteDialog(
                  context: context,
                  messageCount: 1,
                  isPrivateChat: chat?.type == ChatType.private &&
                      chat?.isSavedMessages != true,
                  isSavedMessages: chat?.isSavedMessages == true,
                  counterpartName: chat?.title ?? 'this person',
                );
                if (scope == null || !context.mounted) return;

                final serverId = int.tryParse(messageModel.id ?? '') ?? 0;
                if (serverId <= 0) {
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text(
                          'This message is still syncing. Wait until it is sent before deleting.',
                        ),
                      ),
                    );
                  return;
                }

                try {
                  await ref
                      .read(chattingControllerProvider)
                      .deleteMessages(
                        roomId: chatId,
                        messages: <MessageModel>[messageModel],
                        deleteScope: scope,
                      );
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Could not delete message. Please try again.',
                        ),
                      ),
                    );
                  }
                  debugPrint('Delete system message failed: $error');
                }
              }());
            },
          ),
        );
        Overlay.of(context).insert(overlayEntry);
      }

      Offset? systemTapPosition;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) =>
            systemTapPosition = details.globalPosition,
        onTap: () => openSystemMessageMenuAt(
          systemTapPosition ?? Offset.zero,
        ),
        onLongPressStart: (details) =>
            openSystemMessageMenuAt(details.globalPosition),
        onSecondaryTapUp: (details) =>
            openSystemMessageMenuAt(details.globalPosition),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ZenoraThemeColors.of(context).incomingReplySurface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  body,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).incomingText,
                    fontSize: 13,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final keyValue = (key as ValueKey).value;
    final canDeleteMessage = canDeleteZenoraMessage(
      isOwnMessage: isCurrentUserAuthor,
      chatType: chat?.type,
      isSavedMessages: chat?.isSavedMessages ?? false,
      isRoomOwner: chat?.isOwner ?? false,
      canDeleteMessages: chat?.canDeleteMessages ?? false,
      isSiteAdmin: ref.read(userProvider)?.isAdmin ?? false,
    );
    bool isPinned = messageModel.isPinned;
    bool isEdited = messageModel.isEdited;
    bool isForwarded = messageModel.isForward ||
        messageModel.forwardedFromMessageId > 0 ||
        messageModel.forwardOrigin != null;
    final forwardOrigin = messageModel.forwardOrigin;
    final forwardName = (forwardOrigin?.name ??
            messageModel.forwardedFromName ??
            '')
        .trim();
    final canOpenForwardSource =
        messageModel.forwardedFromMessageId > 0 &&
        messageModel.forwardedFromSourceRoomId > 0 &&
        (forwardOrigin?.canOpen ?? true);
    final themeColors = ZenoraThemeColors.of(context);
    final metadataColor = isSentByMe
        ? themeColors.outgoingMetadata
        : themeColors.incomingMetadata;
    final bubbleTextColor = isSentByMe
        ? themeColors.outgoingBubbleText
        : themeColors.incomingText;
    Alignment messageAlignment =
        isSentByMe ? Alignment.centerRight : Alignment.centerLeft;
    IconData messageState = getMessageStateIcon(messageModel);
    final videoContent = messageModel.content;
    final bool isVideoNote =
        messageModel.messageContentType == MessageContentType.video &&
        videoContent is VideoContent &&
        videoContent.isVideoNote;
    bool noBackGround =
        messageModel.messageContentType == MessageContentType.sticker ||
            messageModel.messageContentType == MessageContentType.emoji ||
            isVideoNote;
    final bool isTextMessage =
        messageModel.messageContentType == MessageContentType.text ||
            messageModel.messageContentType == MessageContentType.link;
    bool mediaMessage =
        messageModel.messageContentType == MessageContentType.audio ||
            messageModel.messageContentType == MessageContentType.image ||
            messageModel.messageContentType == MessageContentType.video ||
            messageModel.messageContentType == MessageContentType.GIF;

    final bool isVisualMediaMessage =
        messageModel.messageContentType == MessageContentType.image ||
        (messageModel.messageContentType == MessageContentType.video &&
            !(messageModel.content is VideoContent &&
                (messageModel.content as VideoContent).isVideoNote)) ||
        messageModel.messageContentType == MessageContentType.GIF ||
        messageModel.messageContentType == MessageContentType.sticker;
    final bool isVoiceMessage =
        messageModel.messageContentType == MessageContentType.audio &&
        messageModel.content is AudioContent &&
        (messageModel.content as AudioContent).isMusic != true;
    final String mediaCaption = messageModel.content is ImageContent
        ? ((messageModel.content as ImageContent).caption ?? '')
        : messageModel.content is VideoContent
            ? ((messageModel.content as VideoContent).caption ?? '')
            : '';
    final bool showMediaStatusOverlay = !isForwarded &&
        (isVisualMediaMessage || isVoiceMessage) &&
        mediaCaption.trim().isEmpty &&
        messageModel.reactions.isEmpty;

    final bubbleGroupPosition = noBackGround
        ? ZenoraMessageGroupPosition.single
        : groupPosition;
    final isBubbleGroupStart =
        bubbleGroupPosition == ZenoraMessageGroupPosition.single ||
            bubbleGroupPosition == ZenoraMessageGroupPosition.first;
    final isBubbleGroupEnd =
        bubbleGroupPosition == ZenoraMessageGroupPosition.single ||
            bubbleGroupPosition == ZenoraMessageGroupPosition.last;
    final bubbleShape = isVideoNote
        ? const RoundedRectangleBorder(borderRadius: BorderRadius.zero)
        : ZenoraMessageBubbleBorder(
            isOutgoing: isSentByMe,
            position: bubbleGroupPosition,
            hasTail: !noBackGround && !mediaMessage,
          );
    final bubbleGradient =
        isSentByMe && !noBackGround ? themeColors.outgoingBubbleGradient : null;


    BuildContext? bubbleAnchorContext;
    Offset? tapPosition;

    final currentUser = ref.read(userProvider);
    final copyText = text.trim().isNotEmpty
        ? text.trim()
        : (messageModel.content?.getContent() ?? '').trim();
    final stickerName = (messageModel.content?.toJson()['stickerName'] ?? '')
        .toString()
        .trim();
    final isStickerMessage =
        messageModel.messageContentType == MessageContentType.sticker &&
            stickerName.isNotEmpty;
    final canEditMessage = chat != null &&
        !isForwarded &&
        messageModel.messageContentType != MessageContentType.sticker &&
        canEditZenoraMessage(
          isOwnMessage: isCurrentUserAuthor,
          chatType: chat!.type,
          isSavedMessages: chat!.isSavedMessages,
          isSiteAdmin: currentUser?.isAdmin ?? false,
          isRoomOwner: chat!.isOwner,
          canEditMessages: chat!.canEditMessages,
        );
    final canPinMessage = chat != null &&
        (int.tryParse(messageModel.id ?? '') ?? 0) > 0 &&
        canPinZenoraMessage(
          chatType: chat!.type,
          isSiteAdmin: currentUser?.isAdmin ?? false,
          isRoomOwner: chat!.isOwner,
          canPinMessages: chat!.canPinMessages,
        );
    final canViewSenderProfile = !isCurrentUserAuthor &&
        chat?.type != ChatType.channel &&
        (int.tryParse(messageModel.senderId) ?? 0) > 0;
    final canStartPrivateChat = !isCurrentUserAuthor &&
        chat?.type == ChatType.group &&
        (int.tryParse(messageModel.senderId) ?? 0) > 0;

    void showMenuNotice(String message, {bool isError = false}) {
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            behavior: SnackBarBehavior.floating,
            backgroundColor: isError ? const Color(0xFF9B3535) : null,
          ),
        );
    }

    Future<String> resolveMessageMediaPath() async {
      String? localPath;
      String? rawUrl;
      String? fileName;
      String? storedName;
      int uploadId = 0;

      final content = messageModel.content;
      if (content is ImageContent) {
        localPath = content.filePath;
        rawUrl = content.downloadUrl ?? content.mediaUrl;
        fileName = content.fileName;
        uploadId = content.uploadId ?? 0;
      } else if (content is VideoContent) {
        localPath = content.filePath;
        rawUrl = content.downloadUrl ?? content.mediaUrl;
        fileName = content.fileName;
        storedName = content.storedName;
        uploadId = content.uploadId ?? 0;
      } else {
        throw StateError('This message does not contain a gallery item.');
      }

      final suppliedPath = (localPath ?? '').trim();
      if (suppliedPath.isNotEmpty) {
        final file = File(suppliedPath);
        if (await file.exists() && await file.length() > 0) {
          return file.path;
        }
      }

      final client = ZenoraApiClient.instance;
      var protectedUrl = '';
      final raw = (rawUrl ?? '').trim();
      if (raw.isNotEmpty) {
        final resolved = client.resolvePublicUrl(raw);
        final uri = Uri.tryParse(resolved);
        protectedUrl = uri != null &&
                uri.path.endsWith('/media_download.php')
            ? resolved
            : client.mediaDownloadUrlFromPublicUrl(raw);
      }
      if (protectedUrl.isEmpty && (storedName ?? '').trim().isNotEmpty) {
        protectedUrl = client.mediaDownloadUrl(storedName);
      }
      if (protectedUrl.isEmpty) {
        throw StateError('The media download URL is unavailable.');
      }

      final safeName = (fileName ?? '').trim().isNotEmpty
          ? fileName!.trim().split('/').last
          : 'zenora-media-${messageModel.id ?? messageModel.localId}';
      final safeRoom = chatId.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
      final safeMessage = (messageModel.id ?? messageModel.localId)
          .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
      return ZenoraMediaTransferManager.instance.download(
        url: protectedUrl,
        fileName: safeName,
        cacheKey:
            'gallery-$safeRoom-$safeMessage-${uploadId > 0 ? uploadId : 0}',
      );
    }

    Future<void> saveMessageMediaToGallery() async {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth && !permission.hasAccess) {
        throw StateError('Allow Zenora chat to access your gallery and try again.');
      }
      final path = await resolveMessageMediaPath();
      final content = messageModel.content;
      final rawFileName = content is ImageContent
          ? content.fileName
          : content is VideoContent
              ? content.fileName
              : null;
      final fileName = (rawFileName ?? '').trim().isNotEmpty
          ? rawFileName!.trim().split('/').last
          : 'Zenora media';
      AssetEntity? saved;
      if (content is ImageContent) {
        saved = await PhotoManager.editor.saveImageWithPath(
          path,
          title: fileName,
        );
      } else if (content is VideoContent) {
        saved = await PhotoManager.editor.saveVideo(
          File(path),
          title: fileName,
        );
      }
      if (saved == null) {
        throw StateError('The media could not be saved to your gallery.');
      }
    }

    Future<String> resolveMessageDocumentPath() async {
      final rawContent = messageModel.content;
      final data = rawContent?.toJson() ?? <String, dynamic>{};
      final document = rawContent is DocumentContent
          ? rawContent
          : DocumentContent(
              filePath: data['filePath']?.toString(),
              fileName: data['fileName']?.toString(),
              mediaUrl: (data['fileUrl'] ?? data['mediaUrl'])?.toString(),
              downloadUrl: data['downloadUrl']?.toString(),
              storedName: data['storedName']?.toString(),
              mime: data['mime']?.toString(),
              sizeBytes: (data['sizeBytes'] as num?)?.toInt(),
            );

      final localPath = (document.filePath ?? '').trim();
      if (localPath.isNotEmpty) {
        final localFile = File(localPath);
        if (await localFile.exists() && await localFile.length() > 0) {
          return localFile.path;
        }
      }

      final client = ZenoraApiClient.instance;
      final rawUrl = (document.downloadUrl ?? document.mediaUrl ?? '').trim();
      var protectedUrl = '';
      if (rawUrl.isNotEmpty) {
        final resolved = client.resolvePublicUrl(rawUrl);
        final uri = Uri.tryParse(resolved);
        protectedUrl = uri != null && uri.path.endsWith('/media_download.php')
            ? resolved
            : client.mediaDownloadUrlFromPublicUrl(rawUrl);
      }
      if (protectedUrl.isEmpty && (document.storedName ?? '').trim().isNotEmpty) {
        protectedUrl = client.mediaDownloadUrl(document.storedName);
      }
      if (protectedUrl.isEmpty) {
        throw StateError('The file download link is unavailable.');
      }

      final rawFileName = (document.fileName ?? '').trim();
      final fileName = rawFileName.isNotEmpty
          ? rawFileName.split('/').last
          : (document.storedName ?? '').split('/').last;
      final messageKey = (messageModel.id ?? messageModel.localId).trim();
      return ZenoraMediaTransferManager.instance.download(
        url: protectedUrl,
        fileName: fileName.isNotEmpty ? fileName : 'Zenora-file',
        // Share the document bubble cache key so an existing or in-flight
        // download is reused instead of transferring the same file twice.
        cacheKey: 'document_${chatId}:$messageKey',
      );
    }

    Future<void> saveMessageDocumentToDownloads() async {
      final rawContent = messageModel.content;
      final data = rawContent?.toJson() ?? <String, dynamic>{};
      final document = rawContent is DocumentContent
          ? rawContent
          : DocumentContent(
              fileName: data['fileName']?.toString(),
              mime: data['mime']?.toString(),
            );
      final path = await resolveMessageDocumentPath();
      final rawFileName = (document.fileName ?? '').trim();
      final fileName = rawFileName.isNotEmpty
          ? rawFileName.split('/').last
          : path.split('/').last;
      await ZenoraDownloadsExportService.instance.saveFile(
        filePath: path,
        fileName: fileName,
        mimeType: document.mime,
      );
    }

    Future<void> saveMessageToSavedMessages() async {
      final controller = ref.read(chattingControllerProvider);
      final savedChat = await controller.ensureSavedMessagesChat();
      final targetId = (savedChat?.id ?? '').trim();
      if (targetId.isEmpty || targetId == chatId) {
        throw StateError('Saved Messages is not available.');
      }
      await controller.forwardMessages(
        sourceRoomId: chatId,
        targetRoomId: targetId,
        messages: <MessageModel>[messageModel],
      );
    }

    Future<void> toggleStickerFavorite() async {
      final repository = StickerRepository();
      final catalog = await repository.loadCatalog();
      final favorites = List<String>.from(catalog.preferences.favorites);
      if (favorites.contains(stickerName)) {
        favorites.remove(stickerName);
      } else {
        favorites.insert(0, stickerName);
      }
      await repository.savePreferences(
        catalog.preferences.copyWith(favorites: favorites),
      );
    }

    Future<void> openSenderPrivateChat() async {
      final sender = await ref
          .read(chatsViewModelProvider.notifier)
          .getUser(messageModel.senderId);
      if (sender == null) throw StateError('The sender profile is unavailable.');
      final signedInUserId = (ref.read(userProvider)?.id ?? '').trim();
      if (signedInUserId.isEmpty) {
        throw StateError('Your account session is unavailable.');
      }
      final opened = await ref.read(homeRemoteRepositoryProvider).openDirectChat(
            currentUserId: signedInUserId,
            otherUser: sender,
          );
      final chats = ref.read(chatsViewModelProvider.notifier);
      final existing = chats.getChatById(opened.id ?? '');
      final targetChat = existing ?? opened;
      if (existing == null) chats.addChat(opened);
      if (!context.mounted) return;
      context.push(
        Routes.chatScreen,
        extra: <dynamic>[targetChat, const <MessageModel>[]],
      );
    }

    void openMessageMenuAt(Offset position) {
      if (onTapOverride != null) {
        onTapOverride!();
        return;
      }
      if (onPress != null) {
        onLongPress(messageModel);
        return;
      }
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      final anchorRect = Rect.fromCenter(
        center: position,
        width: 1,
        height: 1,
      );
      late OverlayEntry overlayEntry;
      overlayEntry = OverlayEntry(
        builder: (_) => FloatingMenuOverlay(
          anchorRect: anchorRect,
          isSentByMe: isCurrentUserAuthor,
          showDelete: canDeleteMessage,
          showPin: canPinMessage,
          showEdit: canEditMessage,
          stickerFavorite: null,
          onSelectMessage: () {
            overlayEntry.remove();
            onLongPress(messageModel);
          },
          quickReactions: reactionPolicy.enabled &&
                  reactionPolicy.canReact &&
                  messageModel.id != null &&
                  onReact != null
              ? reactionPolicy.quickReactionEmojis
              : const <String>[],
          onQuickReact: (emoji) {
            overlayEntry.remove();
            if (reactionPolicy.allows(emoji)) {
              unawaited(onReact!(emoji));
            }
          },
          onMoreReactions: reactionPolicy.enabled &&
                  reactionPolicy.canReact &&
                  onReact != null
              ? () {
                  overlayEntry.remove();
                  unawaited(_openReactionPicker(context));
                }
              : null,
          onDismiss: () => overlayEntry.remove(),
          onReply: () {
            overlayEntry.remove();
            onReply(messageModel);
          },
          onCopy: () {
            overlayEntry.remove();
            if (copyText.isNotEmpty) {
              Clipboard.setData(ClipboardData(text: copyText));
              showMenuNotice('Message copied.');
            }
          },
          onSaveToSavedMessages:
              chat?.isSavedMessages != true &&
                      (int.tryParse(messageModel.id ?? '') ?? 0) > 0
                  ? () {
            overlayEntry.remove();
            unawaited(() async {
              try {
                await saveMessageToSavedMessages();
                showMenuNotice('Saved to Saved Messages.');
              } catch (error) {
                showMenuNotice(
                  'Could not save this message. Please try again.',
                  isError: true,
                );
                debugPrint('Save message to Saved Messages failed: $error');
              }
            }());
                  }
                  : null,
          onSaveToGallery: messageModel.content is ImageContent ||
                  messageModel.content is VideoContent
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await saveMessageMediaToGallery();
                      showMenuNotice('Saved to Gallery.');
                    } catch (error) {
                      showMenuNotice(
                        error is StateError
                            ? error.message.toString()
                            : 'Could not save this media to your gallery.',
                        isError: true,
                      );
                      debugPrint('Save message media to gallery failed: $error');
                    }
                  }());
                }
              : null,
          onSaveToDownloads:
              messageModel.messageContentType == MessageContentType.file
                  ? () {
                      overlayEntry.remove();
                      unawaited(() async {
                        try {
                          await saveMessageDocumentToDownloads();
                          showMenuNotice('Saved to Downloads.');
                        } catch (error) {
                          showMenuNotice(
                            error is StateError
                                ? error.message.toString()
                                : 'Could not save this file to Downloads.',
                            isError: true,
                          );
                          debugPrint('Save message file to Downloads failed: $error');
                        }
                      }());
                    }
                  : null,
          onSaveMusic: messageModel.content is AudioContent &&
                  (messageModel.content as AudioContent).isMusic == true
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      final audio = messageModel.content as AudioContent;
                      final track = ZenoraMusicTrack.fromMessage(
                        roomId: chatId,
                        messageId: messageModel.id ?? messageModel.localId,
                        content: audio,
                      );
                      await ZenoraMusicExportService.instance.saveTrack(track);
                      showMenuNotice('Music saved to your device.');
                    } catch (error) {
                      showMenuNotice(
                        'Could not save this music. Please try again.',
                        isError: true,
                      );
                      debugPrint('Save message music failed: $error');
                    }
                  }());
                }
              : null,
          onToggleFavoriteSticker: isStickerMessage
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await toggleStickerFavorite();
                      showMenuNotice(
                        'Sticker favorites updated.',
                      );
                    } catch (error) {
                      showMenuNotice(
                        'Could not update sticker favorites.',
                        isError: true,
                      );
                      debugPrint('Toggle sticker favorite failed: $error');
                    }
                  }());
                }
              : null,
          onViewProfile: canViewSenderProfile
              ? () {
                  overlayEntry.remove();
                  context.push(
                    Routes.userProfile,
                    extra: messageModel.senderId,
                  );
                }
              : null,
          onStartPrivateChat: canStartPrivateChat
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await openSenderPrivateChat();
                    } catch (error) {
                      showMenuNotice(
                        'Could not open a private conversation.',
                        isError: true,
                      );
                      debugPrint('Start private chat from message failed: $error');
                    }
                  }());
                }
              : null,
          onForward: () {
            overlayEntry.remove();
            unawaited(openForwardDestination(
              context: context,
              ref: ref,
              sourceRoomId: chatId,
              messages: <MessageModel>[messageModel],
            ));
          },
          onSaveGif: messageModel.content is GIFContent &&
                  ((messageModel.content as GIFContent).uploadId ?? 0) > 0
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await ZenoraApiClient.instance.saveGifToLibrary(
                        (messageModel.content as GIFContent).uploadId!,
                      );
                      showMenuNotice('GIF saved to your collection.');
                    } catch (error) {
                      showMenuNotice(
                        'Could not save this GIF. Please try again.',
                        isError: true,
                      );
                      debugPrint('GIF save from message failed: $error');
                    }
                  }());
                }
              : null,
          onPin: () {
            overlayEntry.remove();
            onPin(messageModel);
          },
          onEdit: () {
            overlayEntry.remove();
            onEdit(messageModel);
          },
          onDelete: () {
            overlayEntry.remove();
            unawaited(() async {
              final scope = await showZenoraMessageDeleteDialog(
                context: context,
                messageCount: 1,
                isPrivateChat: chat?.type == ChatType.private &&
                    chat?.isSavedMessages != true,
                isSavedMessages: chat?.isSavedMessages == true,
                counterpartName: chat?.title ?? 'this person',
              );
              if (scope == null || !context.mounted) return;

              final serverId = int.tryParse(messageModel.id ?? '') ?? 0;
              if (serverId <= 0) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text(
                        'This message is still syncing. Wait until it is sent before deleting.',
                      ),
                    ),
                  );
                return;
              }

              try {
                await ref
                    .read(chattingControllerProvider)
                    .deleteMessages(
                      roomId: chatId,
                      messages: <MessageModel>[messageModel],
                      deleteScope: scope,
                    );
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Could not delete message. Please try again.',
                      ),
                    ),
                  );
                }
                debugPrint('Delete message failed: $error');
              }
            }());
          },
          pinned: messageModel.isPinned,
          showCopy: copyText.isNotEmpty,
          showGroupReaders: chat?.type == ChatType.group &&
              isSentByMe &&
              (int.tryParse(messageModel.id ?? '') ?? 0) > 0,
          readByCount: messageModel.readByCount,
          onViewReaders: () {
            overlayEntry.remove();
            unawaited(_showGroupMessageReaders(
              context,
              roomId: int.tryParse(chatId) ?? 0,
              messageId: int.tryParse(messageModel.id ?? '') ?? 0,
              readByCount: messageModel.readByCount,
            ));
          },
        ),
      );
      Overlay.of(context).insert(overlayEntry);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) => tapPosition = details.globalPosition,
      onDoubleTap: onPress == null &&
              reactionPolicy.canReact &&
              reactionPolicy.allows('❤️') &&
              onReact != null &&
              int.tryParse(messageModel.id ?? '') != null
          ? () => unawaited(onReact!('❤️'))
          : null,
      onSecondaryTapUp: (details) =>
          openMessageMenuAt(details.globalPosition),
      onLongPressStart: selectionGestureManagedByParent
          ? null
          : (details) {
              if (onPress != null) {
                onLongPress(messageModel);
              } else {
                openMessageMenuAt(details.globalPosition);
              }
            },
      onTap: onTapOverride ??
          (onPress == null
              ? () {
                  final fallbackPosition = bubbleAnchorContext == null
                      ? Offset.zero
                      : () {
                          final renderObject =
                              bubbleAnchorContext!.findRenderObject();
                          return renderObject is RenderBox &&
                                  renderObject.hasSize
                              ? renderObject.localToGlobal(
                                  renderObject.size.center(Offset.zero),
                                )
                              : Offset.zero;
                        }();
                  openMessageMenuAt(tapPosition ?? fallbackPosition);
                }
              : () => onLongPress(messageModel)),
      child: Align(
        alignment: messageAlignment,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              isSentByMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [

            Container(
          margin: EdgeInsets.only(
            top: isBubbleGroupStart ? 2 : 0,
            bottom: isBubbleGroupEnd ? 2 : 0,
          ),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75,
          ),
          key: ValueKey<String>(
            // Keep the media subtree mounted when an optimistic local message
            // receives its server ID, so a playing GIF does not restart.
            'message-bubble-$chatId-${messageModel.localId.isNotEmpty ? messageModel.localId : (messageModel.id ?? keyValue.toString())}',
          ),
          child: ZenoraSwipeToReplyBubble(
            child: ZenoraMessageBubbleSurface(
            color: !isSentByMe && !noBackGround ? themeColors.incomingBubble : null,
            gradient: bubbleGradient,
            repaint: bubbleRepaint,
            shape: bubbleShape,
            child: Padding(
              padding: isVideoNote
                  ? EdgeInsets.zero
                  : EdgeInsets.symmetric(
                      horizontal: mediaMessage ? 3 : 12,
                      vertical: mediaMessage ? 3 : 7,
                    ),
              child: Builder(
                builder: (bubbleContext) {
              bubbleAnchorContext = bubbleContext;
              final showChannelComments = showExtention &&
                  chat?.type == ChatType.channel &&
                  messageModel.parentMessage == null &&
                  !isForwarded &&
                  messageModel.channelCommentsGroupRoomId > 0 &&
                  messageModel.channelCommentsRootMessageId > 0;
              // Text messages need one shared intrinsic content width so the
              // sender heading and bidi body align against the real bubble edges.
              // Other message types keep their previous shrink-wrap behavior.
              final Widget nonForwardedMetadata =
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isPinned) ...[
                            Transform.rotate(
                              angle: 45 * (3.141592653589793 / 180),
                              child: Icon(
                                Icons.push_pin_rounded,
                                size: 12,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          if (isEdited) ...[
                            Text(
                              "edited",
                              style: TextStyle(
                                fontSize: 11,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          if (chat?.type == ChatType.channel ||
                              messageModel.viewCount > 0) ...[
                            Icon(
                              Icons.remove_red_eye_outlined,
                              size: 12,
                              color: metadataColor,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              messageModel.viewCount.toString(),
                              style: TextStyle(
                                fontSize: 10,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            key: ValueKey(
                              '$keyValue${MessageKeys.messageTimePostfix.value}',
                            ),
                            formatTimestamp(messageModel.timestamp),
                            style: TextStyle(
                              fontSize: 11,
                              color: metadataColor,
                            ),
                          ),
                          if (isSentByMe) ...[
                            const SizedBox(width: 4),
                            Icon(
                              key: ValueKey(
                                '$keyValue${MessageKeys.messageStatusPostfix.value}',
                              ),
                              messageState,
                              size: 12,
                              color: messageModel.hasReadReceipt
                                  ? const Color(0xFF4DA3FF)
                                  : metadataColor,
                            ),
                          ],
                        ],
                      ),
                    );
              final bubbleColumn = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: (isForwarded || isTextMessage)
                    ? CrossAxisAlignment.stretch
                    : showInfo && !isSentByMe
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.end,
                children: [
                  if (!isTextMessage &&
                      !mediaMessage &&
                      messageModel.messageContentType != MessageContentType.sticker &&
                      !isVideoNote)
                    IntrinsicWidth(
                      child: SenderNameWidget(
                        keyValue,
                        nameColor,
                        showInfo: showInfo,
                        isSentByMe: isSentByMe,
                        userId: messageModel.senderId,
                        senderDisplayName:
                            messageModel.searchSenderDisplayName,
                        physicalLeftAlignment: true,
                        isGroup: chat?.type == ChatType.group &&
                            !messageModel.isChannelGroupMirror,
                        isChannelGroupMirror:
                            messageModel.isChannelGroupMirror,
                        roomId: int.tryParse(chatId) ?? 0,
                      ),
                    ),
                  if (isForwarded)
                    Align(
                      key: ValueKey<String>(
                        'forward-header-$chatId-${messageModel.id ?? messageModel.localId}',
                      ),
                      alignment: Alignment.centerLeft,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: canOpenForwardSource
                              ? () => unawaited(openForwardSourceMessage(
                                    context: context,
                                    ref: ref,
                                    message: messageModel,
                                  ))
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  FontAwesomeIcons.share,
                                  size: 12,
                                  color: metadataColor,
                                ),
                                const SizedBox(width: 6),
                                FutureBuilder<Uint8List?>(
                                  future: forwardOrigin != null &&
                                          forwardOrigin.avatarPath.isNotEmpty
                                      ? ZenoraApiClient.instance.downloadAvatarBytes(
                                          forwardOrigin.avatarPath,
                                        )
                                      : null,
                                  builder: (context, snapshot) {
                                    final bytes = snapshot.data;
                                    final initial = forwardName.isNotEmpty
                                        ? forwardName.substring(0, 1).toUpperCase()
                                        : '?';
                                    return CircleAvatar(
                                      radius: 12,
                                      backgroundColor: themeColors.incomingBubble,
                                      backgroundImage: bytes != null
                                          ? MemoryImage(bytes)
                                          : null,
                                      child: bytes == null
                                          ? Text(
                                              initial,
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: bubbleTextColor,
                                              ),
                                            )
                                          : null,
                                    );
                                  },
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  fit: FlexFit.loose,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Forwarded from',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: metadataColor,
                                          height: 1.1,
                                        ),
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            fit: FlexFit.loose,
                                            child: Text(
                                              forwardName.isEmpty ? 'Unknown' : forwardName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: bubbleTextColor,
                                                height: 1.2,
                                              ),
                                            ),
                                          ),
                                          if (forwardOrigin?.isVerified == true) ...[
                                            const SizedBox(width: 3),
                                            Icon(
                                              Icons.verified_rounded,
                                              size: 12,
                                              color: Theme.of(context).colorScheme.primary,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (canOpenForwardSource)
                                  Icon(
                                    Icons.north_west_rounded,
                                    size: 12,
                                    color: metadataColor,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (!isTextMessage &&
                      (parentMessage != null ||
                          messageModel.replyPreview?.isNotEmpty == true))
                    ParentMessage(
                      parentMessage: parentMessage,
                      replyPreview: messageModel.replyPreview,
                      onTap: _replyPreviewTap(),
                      accentColor: _replyPreviewAccentColor(),
                      useIdentityAccent: _useReplyPreviewIdentityAccent,
                      isOutgoing: isSentByMe,
                    ),
                  Builder(
                    builder: (mediaContext) {
                      final media = _createMessageTile(
                        mediaContext,
                        messageModel.messageContentType,
                        keyValue,
                        ref,
                        messageModel.isAppropriate
                            ? text
                            : 'This message has inappropriate content.',
                      );
                      if (!isVisualMediaMessage) return media;
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          children: [
                            media,
                            if (showMediaStatusOverlay)
                              PositionedDirectional(
                                end: 6,
                                bottom: 6,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(.48),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isPinned) ...[
                                          Transform.rotate(
                                            angle: 45 * (3.141592653589793 / 180),
                                            child: const Icon(Icons.push_pin_rounded, size: 11, color: Colors.white),
                                          ),
                                          const SizedBox(width: 3),
                                        ],
                                        if (isEdited) ...[
                                          const Text(
                                            'edited',
                                            style: TextStyle(color: Colors.white70, fontSize: 9),
                                          ),
                                          const SizedBox(width: 3),
                                        ],
                                        if (chat?.type == ChatType.channel || messageModel.viewCount > 0) ...[
                                          const Icon(Icons.remove_red_eye_outlined, size: 11, color: Colors.white),
                                          const SizedBox(width: 2),
                                          Text(
                                            messageModel.viewCount.toString(),
                                            style: const TextStyle(color: Colors.white, fontSize: 9),
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          formatTimestamp(messageModel.timestamp),
                                          style: const TextStyle(color: Colors.white, fontSize: 10),
                                        ),
                                        if (isSentByMe) ...[
                                          const SizedBox(width: 4),
                                          Icon(
                                            messageState,
                                            size: 12,
                                            color: messageModel.hasReadReceipt
                                                ? const Color(0xFF4DA3FF)
                                                : Colors.white,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (isTextMessage && !isForwarded)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _buildReactionBar(context),
                    )
                  else
                    _buildReactionBar(context),
                  if (reactionPolicy.enabled &&
                      messageModel.reactions.isNotEmpty &&
                      int.tryParse(messageModel.id ?? '') != null)
                    const SizedBox(height: 18),
                  if (isForwarded)
                    Align(
                      alignment: Alignment.centerRight,
                      child:
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isPinned) ...[
                              Transform.rotate(
                                angle: 45 * (3.141592653589793 / 180),
                                child: Icon(
                                 Icons.push_pin_rounded,
                                 size: 12,
                                 color: metadataColor,
                               ),
                              ),
                              const SizedBox(width: 2),
                            ],
                            if (isEdited) ...[
                              Text(
                                "edited",
                                style: TextStyle(
                                  fontSize: 11,
                                  color: metadataColor,
                                ),
                              ),
                              const SizedBox(width: 2),
                            ],
                            if (chat?.type == ChatType.channel ||
                                messageModel.viewCount > 0) ...[
                              Icon(Icons.remove_red_eye_outlined,
                                size: 12,
                                color: metadataColor,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                messageModel.viewCount.toString(),
                                style: TextStyle(fontSize: 10, color: metadataColor,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              key: ValueKey(
                                '$keyValue${MessageKeys.messageTimePostfix.value}',
                              ),
                              formatTimestamp(messageModel.timestamp),
                              style: TextStyle(
                                fontSize: 11,
                                color: metadataColor,
                              ),
                            ),
                            if (isSentByMe) ...[
                              const SizedBox(width: 4),
                              Icon(
                                key: ValueKey(
                                  '$keyValue${MessageKeys.messageStatusPostfix.value}',
                                ),
                                messageState,
                                size: 12,
                                color: messageModel.hasReadReceipt
                                    ? const Color(0xFF4DA3FF)
                                    : metadataColor,
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else if (isTextMessage)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: nonForwardedMetadata,
                    )
                  else if (!showMediaStatusOverlay)
                    nonForwardedMetadata,
                  if (showChannelComments)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AnnouncementExtenstion(
                        key: ValueKey<String>(
                          'channel-comments-$chatId-${messageModel.id ?? messageModel.localId}',
                        ),
                        isSentByMe: isSentByMe,
                        message: messageModel,
                        thread: thread,
                        chatId: chatId,
                        chatModel: chat,
                      ),
                    ),
                ],
              );
              return (isForwarded || isTextMessage)
                  ? IntrinsicWidth(child: bubbleColumn)
                  : bubbleColumn;
                },
              ),
            ),
          ),
          ),
        ),
            if (inlineRows.isNotEmpty &&
                chat?.accountType == 'bot' &&
                (int.tryParse(chatId) ?? 0) > 0 &&
                (int.tryParse(messageModel.id ?? '') ?? 0) > 0)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  top: 3,
                  start: 2,
                  end: 2,
                  bottom: 3,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.75,
                  ),
                  child: StickerBotInlineKeyboard(
                    rows: inlineRows,
                    onPressed: (data) async {
                      await ZenoraApiClient.instance.stickerBotCallback(
                        roomId: int.parse(chatId),
                        messageId: int.parse(messageModel.id!),
                        data: data,
                      );
                      await ref
                          .read(chattingControllerProvider)
                          .syncNewMessages(
                            chatId: chatId,
                            forceRefresh: true,
                          );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _createMessageTile(
      BuildContext context, MessageContentType contentType, keyValue, ref, String text) {
    final bool isVoiceMessage =
        contentType == MessageContentType.audio &&
        messageModel.content is AudioContent &&
        (messageModel.content as AudioContent).isMusic != true;
    final bool isForwardedMessage = messageModel.isForward ||
        messageModel.forwardedFromMessageId > 0 ||
        messageModel.forwardOrigin != null;
    final bool showVoiceStatus = isVoiceMessage &&
        !isForwardedMessage &&
        !messageModel.isEdited &&
        chat?.type != ChatType.channel &&
        messageModel.viewCount == 0 &&
        messageModel.reactions.isEmpty;
    final IconData voiceMessageState = getMessageStateIcon(messageModel);

    switch (contentType) {
      case MessageContentType.text || MessageContentType.link:
        return textMessage(
          context,
          keyValue,
          ref,
          text,
        );
      case MessageContentType.image:
        final imageContent = messageModel.content;
        if (imageContent is ImageContent) {
          return ZenoraPhotoMessageWidget(
            content: imageContent,
            messageKey: messageModel.id ?? messageModel.localId,
            senderName: isSentByMe
                ? 'You'
                : messageModel.senderId,
            timestamp: messageModel.timestamp,
            roomId: int.tryParse(chatId) ?? 0,
            messageId: int.tryParse(messageModel.id ?? '') ?? 0,
            onDownloadTap: onDownloadTap,
            onMediaItemDownloaded: onMediaItemDownloaded,
            autoDownloadEligible: autoDownloadEligible,
            isUploading: imageContent.isUploading,
            uploadProgress: imageContent.uploadProgress,
            uploadFailed: imageContent.uploadFailed,
            uploadingMediaIndex: imageContent.uploadingMediaIndex,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelPhotoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryPhotoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onForward: () {
              unawaited(openForwardDestination(
                context: context,
                ref: ref,
                sourceRoomId: chatId,
                messages: <MessageModel>[messageModel],
              ));
            },
          );
        }
        return ImageMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: imageContent?.toJson()["filePath"],
          fileName: imageContent?.toJson()["fileName"],
          url: imageContent?.toJson()["imageUrl"],
          caption: imageContent?.toJson()["caption"],
        );
      case MessageContentType.video:
        final content = messageModel.content;
        if (content is VideoContent && content.isVideoNote) {
          final videoNoteMessageId = (messageModel.id ?? '').trim().isNotEmpty
              ? messageModel.id!.trim()
              : messageModel.localId.trim();
          return VideoNotePlayerWidget(
            filePath: content.filePath,
            fileName: content.fileName,
            downloadUrl: content.downloadUrl,
            thumbnailUrl: content.thumbnailUrl,
            duration: content.duration,
            caption: content.caption,
            messageKey: '$chatId:$videoNoteMessageId',
            roomId: chatId,
            messageId: videoNoteMessageId,
            uploadId: content.uploadId ?? 0,
            sizeBytes: content.sizeBytes ?? 0,
            autoDownloadEligible: autoDownloadEligible,
            isUploading: content.isUploading,
            uploadProgress: content.uploadProgress,
            uploadFailed: content.uploadFailed,
            uploadError: content.uploadError,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVideoNoteUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVideoNoteUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onDownloadTap: onDownloadTap,
          );
        }
        if (content is VideoContent) {
          return ZenoraVideoMessageWidget(
            content: content,
            messageKey: messageModel.id ?? messageModel.localId,
            roomId: int.tryParse(chatId) ?? 0,
            messageId: int.tryParse(messageModel.id ?? '') ?? 0,
            senderName: isSentByMe ? 'You' : messageModel.senderId,
            timestamp: messageModel.timestamp,
            onDownloadTap: onDownloadTap,
            onMediaDownloaded: onMediaItemDownloaded,
            autoDownloadEligible: autoDownloadEligible,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVideoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVideoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onForward: () {
              unawaited(openForwardDestination(
                context: context,
                ref: ref,
                sourceRoomId: chatId,
                messages: <MessageModel>[messageModel],
              ));
            },
          );
        }
        return VideoPlayerWidget(
          onDownloadTap: onDownloadTap,
          filePath: content?.toJson()["filePath"],
          fileName: content?.toJson()["fileName"],
          url: content?.toJson()["videoUrl"],
        );
      case MessageContentType.audio:
        final audioContent = messageModel.content;
        if (audioContent is AudioContent && audioContent.isMusic == true) {
          return ZenoraMusicMessageWidget(
            roomId: chatId,
            messageId: messageModel.id ?? messageModel.localId,
            isSentByMe: isSentByMe,
            autoDownloadEligible: autoDownloadEligible,
            uploadId: audioContent.uploadId ?? 0,
            highlightSelection: highlightedUploadId != null &&
                audioContent.uploadId == highlightedUploadId,
            title: audioContent.title ?? '',
            artist: audioContent.artist ?? '',
            album: audioContent.album ?? '',
            artworkUrl: audioContent.artworkUrl ?? '',
            artworkPath: audioContent.artworkPath,
            duration: audioContent.duration ?? 0,
            filePath: audioContent.filePath,
            fileName: audioContent.fileName ?? 'music.audio',
            downloadUrl: (audioContent.downloadUrl ?? '').trim().isNotEmpty
                ? audioContent.downloadUrl!
                : (audioContent.mediaUrl == null
                    ? ''
                    : ZenoraApiClient.instance.mediaDownloadUrlFromPublicUrl(
                        audioContent.mediaUrl)),
            mime: audioContent.mime ?? 'audio/mpeg',
            sizeBytes: audioContent.sizeBytes ?? 0,
            isUploading: audioContent.isUploading,
            uploadProgress: audioContent.uploadProgress,
            uploadFailed: audioContent.uploadFailed,
            uploadError: audioContent.uploadError,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVoiceMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVoiceMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onDownloadTap: onDownloadTap,
          );
        }
        final voiceMessageId = (messageModel.id ?? '').trim().isNotEmpty
            ? messageModel.id!.trim()
            : messageModel.localId.trim();
        return ZenoraVoiceMessageWidget(
          roomId: chatId,
          messageId: voiceMessageId,
          messageTimestamp: formatTimestamp(messageModel.timestamp),
          isPinned: messageModel.isPinned,
          isSentByMe: isSentByMe,
          autoDownloadEligible: autoDownloadEligible,
          messageState: voiceMessageState,
          hasReadReceipt: messageModel.hasReadReceipt,
          showMessageStatus: showVoiceStatus,
          duration: audioContent is AudioContent ? audioContent.duration : null,
          sizeBytes: audioContent is AudioContent ? (audioContent.sizeBytes ?? 0) : 0,
          filePath: audioContent?.toJson()["filePath"],
          fileName: audioContent?.toJson()["fileName"],
          url: audioContent is AudioContent ? audioContent.downloadUrl : null,
          isUploading: audioContent is AudioContent && audioContent.isUploading,
          uploadProgress: audioContent is AudioContent ? audioContent.uploadProgress : 0,
          uploadFailed: audioContent is AudioContent && audioContent.uploadFailed,
          uploadError: audioContent is AudioContent ? audioContent.uploadError : null,
          onCancelUpload: () => ref.read(chattingControllerProvider).cancelVoiceMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onRetryUpload: () => ref.read(chattingControllerProvider).retryVoiceMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onDownloadTap: onDownloadTap,
        );
      case MessageContentType.file:
        final document = messageModel.content is DocumentContent
            ? messageModel.content as DocumentContent
            : DocumentContent(
                filePath: messageModel.content?.toJson()['filePath']?.toString(),
                fileName: messageModel.content?.toJson()['fileName']?.toString(),
                mediaUrl: messageModel.content?.toJson()['fileUrl']?.toString(),
              );
        return DocumentMessageWidget(
          messageKey: '$chatId:${messageModel.id ?? messageModel.localId}',
          isSentByMe: isSentByMe,
          onDownloadTap: onDownloadTap,
          filePath: document.filePath,
          url: document.downloadUrl ?? document.mediaUrl,
          fileName: document.fileName,
          sizeBytes: document.sizeBytes,
          autoDownloadEligible: autoDownloadEligible,
          isUploading: document.isUploading,
          uploadProgress: document.uploadProgress,
          uploadFailed: document.uploadFailed,
          uploadError: document.uploadError,
          onCancelUpload: () => ref.read(chattingControllerProvider).cancelDocumentMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onRetryUpload: () => ref.read(chattingControllerProvider).retryDocumentMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          openOptions: () {},
        );
      case MessageContentType.sticker:
        return StickerMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: messageModel.content?.toJson()["filePath"],
          url: messageModel.content?.toJson()["stickerUrl"],
          stickerName: messageModel.content?.toJson()["stickerName"] ?? '',
          previewUrl: (messageModel.content is StickerContent
                  ? (messageModel.content as StickerContent).previewUrl
                  : null) ??
              stickerPreviewUrlFromMediaUrl(messageModel.content?.getMediaURL()),
          onOpenPack: () {
            final stickerName =
                (messageModel.content?.toJson()["stickerName"] ?? '').toString();
            if (stickerName.trim().isEmpty) return;
            unawaited(StickerPackSheet.show(
              context: context,
              stickerName: stickerName,
              onSendSticker: (selectedSticker) {
                return ref.read(chattingControllerProvider).sendStickerMessage(
                  chatId: chatId,
                  stickerName: selectedSticker,
                );
              },
            ));
          },
        );
      case MessageContentType.GIF:
        final gifContent = messageModel.content;
        if (gifContent is GIFContent) {
          return GifMessageWidget(
            filePath: gifContent.filePath,
            fileName: gifContent.fileName ?? 'GIF',
            url: gifContent.mediaUrl ?? '',
            mime: gifContent.mime ?? '',
            downloadUrl: gifContent.downloadUrl,
            thumbnailUrl: gifContent.thumbnailUrl,
            uploadId: gifContent.uploadId ?? 0,
            sizeBytes: gifContent.sizeBytes ?? 0,
            gifWidth: gifContent.gifWidth ?? 0,
            gifHeight: gifContent.gifHeight ?? 0,
            autoDownload: messageModel.id == null,
            autoDownloadEligible: autoDownloadEligible,
            onDownloaded: onDownloadTap,
          );
        }
        return const SizedBox.shrink();
      default:
        return const SizedBox.shrink();
    }
  }
}
), '')}M';
  }

  Widget _buildReactionBar(BuildContext context) {
    if (!reactionPolicy.enabled ||
        messageModel.reactions.isEmpty ||
        int.tryParse(messageModel.id ?? '') == null) {
      return const SizedBox.shrink();
    }
    final themeColors = ZenoraThemeColors.of(context);
    final identitiesHidden = chat?.type == ChatType.channel ||
        messageModel.reactionIdentitiesHidden;
    final showCounter = ZenoraReactionDisplayPolicy.showsCounter(chat?.type);
    final capsuleSurface = isSentByMe
        ? themeColors.outgoingReplySurface
        : themeColors.incomingReplySurface;
    final selectedSurface = Color.alphaBlend(
      themeColors.primaryAccent.withOpacity(.16),
      capsuleSurface,
    );
    final highlightedSurface = Color.alphaBlend(
      themeColors.primaryAccent.withOpacity(.24),
      capsuleSurface,
    );
    final orderedReactions =
        MessageReaction.sortedForDisplay(messageModel.reactions);

    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: 4, end: 4, top: 3, bottom: 3,
      ),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: AlignmentDirectional.topStart,
        child: Wrap(
          spacing: 5,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final reaction in orderedReactions)
              Material(
                key: ValueKey<String>('reaction-${reaction.emoji}'),
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: onReact == null ||
                          !reactionPolicy.canReact ||
                          (!reactionPolicy.allows(reaction.emoji) && !reaction.reacted) ||
                          int.tryParse(messageModel.id ?? '') == null
                      ? null
                      : () => unawaited(onReact!(reaction.emoji)),
                  onLongPress: onReactionDetails,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    constraints: const BoxConstraints(minHeight: 28),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                          ? highlightedSurface
                          : reaction.reacted
                              ? selectedSurface
                              : capsuleSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                            ? themeColors.primaryAccent
                            : reaction.reacted
                                ? themeColors.primaryAccent.withOpacity(.88)
                                : themeColors.secondaryText.withOpacity(0.38),
                        width: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                            ? 1.5
                            : reaction.reacted ? 1.2 : 0.7,
                      ),
                      boxShadow: highlightedReactionEmoji != null && reaction.emoji == highlightedReactionEmoji
                          ? <BoxShadow>[
                              BoxShadow(
                                color: themeColors.primaryAccent.withOpacity(0.22),
                                blurRadius: 10,
                                spreadRadius: 0.5,
                              ),
                            ]
                          : const <BoxShadow>[],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ZenoraAnimatedReactionIcon(
                          messageId: int.tryParse(messageModel.id ?? '') ?? 0,
                          emoji: reaction.emoji,
                          fontSize: 16,
                        ),
                        if (showCounter) ...[
                          const SizedBox(width: 4),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutBack,
                            switchOutCurve: Curves.easeIn,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: ScaleTransition(
                                scale: animation,
                                child: child,
                              ),
                            ),
                            child: Text(
                              _formatReactionCount(reaction.count),
                              key: ValueKey<int>(reaction.count),
                              style: TextStyle(
                                color: reaction.reacted
                                    ? themeColors.primaryAccent
                                    : themeColors.primaryText,
                                fontSize: 12,
                                fontWeight: reaction.reacted
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                        if (!identitiesHidden && reaction.avatars.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          _buildReactionAvatarStack(context, reaction),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String text = (messageModel.content?.toJson()['text'] ?? '').toString();
    final inlineRows = <List<Map<String, String>>>[];
    if (chat?.accountType == 'bot' && text.startsWith(':inline:')) {
      try {
        final decoded = jsonDecode(text.substring(':inline:'.length));
        if (decoded is Map && decoded['buttons'] is List) {
          for (final rawRow in decoded['buttons'] as List) {
            if (rawRow is! List) continue;
            final row = <Map<String, String>>[];
            for (final rawButton in rawRow) {
              if (rawButton is! Map) continue;
              final label = (rawButton['text'] ?? '').toString().trim();
              final data = (rawButton['data'] ?? '').toString();
              if (label.isEmpty || data.isEmpty) continue;
              row.add(<String, String>{'text': label, 'data': data});
            }
            if (row.isNotEmpty) inlineRows.add(row);
          }
          text = (decoded['text'] ?? '').toString();
        }
      } catch (error) {
        debugPrint('[Zenora StickerBot] invalid inline keyboard payload: $error');
      }
    }
    final isSystemMessage = messageModel.isAnnouncement ||
        messageModel.messageType == MessageType.announcement;

    if (isSystemMessage) {
      final body = text.trim();
      if (body.isEmpty) return const SizedBox.shrink();

      final canDeleteSystemMessage = canDeleteZenoraMessage(
        isOwnMessage: isCurrentUserAuthor,
        chatType: chat?.type,
        isSavedMessages: chat?.isSavedMessages ?? false,
        isRoomOwner: chat?.isOwner ?? false,
        canDeleteMessages: chat?.canDeleteMessages ?? false,
        isSiteAdmin: ref.read(userProvider)?.isAdmin ?? false,
      );

      void openSystemMessageMenuAt(Offset position) {
        if (!canDeleteSystemMessage) return;
        late OverlayEntry overlayEntry;
        overlayEntry = OverlayEntry(
          builder: (_) => FloatingMenuOverlay(
            anchorRect: Rect.fromCenter(
              center: position,
              width: 1,
              height: 1,
            ),
            isSentByMe: isCurrentUserAuthor,
            pinned: messageModel.isPinned,
            showDelete: true,
            showReply: false,
            showForward: false,
            showCopy: false,
            showPin: false,
            showEdit: false,
            onDismiss: () => overlayEntry.remove(),
            onReply: () => overlayEntry.remove(),
            onCopy: () => overlayEntry.remove(),
            onForward: () => overlayEntry.remove(),
            onPin: () => overlayEntry.remove(),
            onEdit: () => overlayEntry.remove(),
            onDelete: () {
              overlayEntry.remove();
              unawaited(() async {
                final scope = await showZenoraMessageDeleteDialog(
                  context: context,
                  messageCount: 1,
                  isPrivateChat: chat?.type == ChatType.private &&
                      chat?.isSavedMessages != true,
                  isSavedMessages: chat?.isSavedMessages == true,
                  counterpartName: chat?.title ?? 'this person',
                );
                if (scope == null || !context.mounted) return;

                final serverId = int.tryParse(messageModel.id ?? '') ?? 0;
                if (serverId <= 0) {
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text(
                          'This message is still syncing. Wait until it is sent before deleting.',
                        ),
                      ),
                    );
                  return;
                }

                try {
                  await ref
                      .read(chattingControllerProvider)
                      .deleteMessages(
                        roomId: chatId,
                        messages: <MessageModel>[messageModel],
                        deleteScope: scope,
                      );
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Could not delete message. Please try again.',
                        ),
                      ),
                    );
                  }
                  debugPrint('Delete system message failed: $error');
                }
              }());
            },
          ),
        );
        Overlay.of(context).insert(overlayEntry);
      }

      Offset? systemTapPosition;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) =>
            systemTapPosition = details.globalPosition,
        onTap: () => openSystemMessageMenuAt(
          systemTapPosition ?? Offset.zero,
        ),
        onLongPressStart: (details) =>
            openSystemMessageMenuAt(details.globalPosition),
        onSecondaryTapUp: (details) =>
            openSystemMessageMenuAt(details.globalPosition),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ZenoraThemeColors.of(context).incomingReplySurface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  body,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).incomingText,
                    fontSize: 13,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final keyValue = (key as ValueKey).value;
    final canDeleteMessage = canDeleteZenoraMessage(
      isOwnMessage: isCurrentUserAuthor,
      chatType: chat?.type,
      isSavedMessages: chat?.isSavedMessages ?? false,
      isRoomOwner: chat?.isOwner ?? false,
      canDeleteMessages: chat?.canDeleteMessages ?? false,
      isSiteAdmin: ref.read(userProvider)?.isAdmin ?? false,
    );
    bool isPinned = messageModel.isPinned;
    bool isEdited = messageModel.isEdited;
    bool isForwarded = messageModel.isForward ||
        messageModel.forwardedFromMessageId > 0 ||
        messageModel.forwardOrigin != null;
    final forwardOrigin = messageModel.forwardOrigin;
    final forwardName = (forwardOrigin?.name ??
            messageModel.forwardedFromName ??
            '')
        .trim();
    final canOpenForwardSource =
        messageModel.forwardedFromMessageId > 0 &&
        messageModel.forwardedFromSourceRoomId > 0 &&
        (forwardOrigin?.canOpen ?? true);
    final themeColors = ZenoraThemeColors.of(context);
    final metadataColor = isSentByMe
        ? themeColors.outgoingMetadata
        : themeColors.incomingMetadata;
    final bubbleTextColor = isSentByMe
        ? themeColors.outgoingBubbleText
        : themeColors.incomingText;
    Alignment messageAlignment =
        isSentByMe ? Alignment.centerRight : Alignment.centerLeft;
    IconData messageState = getMessageStateIcon(messageModel);
    final videoContent = messageModel.content;
    final bool isVideoNote =
        messageModel.messageContentType == MessageContentType.video &&
        videoContent is VideoContent &&
        videoContent.isVideoNote;
    bool noBackGround =
        messageModel.messageContentType == MessageContentType.sticker ||
            messageModel.messageContentType == MessageContentType.emoji ||
            isVideoNote;
    final bool isTextMessage =
        messageModel.messageContentType == MessageContentType.text ||
            messageModel.messageContentType == MessageContentType.link;
    bool mediaMessage =
        messageModel.messageContentType == MessageContentType.audio ||
            messageModel.messageContentType == MessageContentType.image ||
            messageModel.messageContentType == MessageContentType.video ||
            messageModel.messageContentType == MessageContentType.GIF;

    final bool isVisualMediaMessage =
        messageModel.messageContentType == MessageContentType.image ||
        (messageModel.messageContentType == MessageContentType.video &&
            !(messageModel.content is VideoContent &&
                (messageModel.content as VideoContent).isVideoNote)) ||
        messageModel.messageContentType == MessageContentType.GIF ||
        messageModel.messageContentType == MessageContentType.sticker;
    final bool isVoiceMessage =
        messageModel.messageContentType == MessageContentType.audio &&
        messageModel.content is AudioContent &&
        (messageModel.content as AudioContent).isMusic != true;
    final String mediaCaption = messageModel.content is ImageContent
        ? ((messageModel.content as ImageContent).caption ?? '')
        : messageModel.content is VideoContent
            ? ((messageModel.content as VideoContent).caption ?? '')
            : '';
    final bool showMediaStatusOverlay = !isForwarded &&
        (isVisualMediaMessage || isVoiceMessage) &&
        mediaCaption.trim().isEmpty &&
        messageModel.reactions.isEmpty;

    final bubbleGroupPosition = noBackGround
        ? ZenoraMessageGroupPosition.single
        : groupPosition;
    final isBubbleGroupStart =
        bubbleGroupPosition == ZenoraMessageGroupPosition.single ||
            bubbleGroupPosition == ZenoraMessageGroupPosition.first;
    final isBubbleGroupEnd =
        bubbleGroupPosition == ZenoraMessageGroupPosition.single ||
            bubbleGroupPosition == ZenoraMessageGroupPosition.last;
    final bubbleShape = isVideoNote
        ? const RoundedRectangleBorder(borderRadius: BorderRadius.zero)
        : ZenoraMessageBubbleBorder(
            isOutgoing: isSentByMe,
            position: bubbleGroupPosition,
            hasTail: !noBackGround && !mediaMessage,
          );
    final bubbleGradient =
        isSentByMe && !noBackGround ? themeColors.outgoingBubbleGradient : null;


    BuildContext? bubbleAnchorContext;
    Offset? tapPosition;

    final currentUser = ref.read(userProvider);
    final copyText = text.trim().isNotEmpty
        ? text.trim()
        : (messageModel.content?.getContent() ?? '').trim();
    final stickerName = (messageModel.content?.toJson()['stickerName'] ?? '')
        .toString()
        .trim();
    final isStickerMessage =
        messageModel.messageContentType == MessageContentType.sticker &&
            stickerName.isNotEmpty;
    final canEditMessage = chat != null &&
        !isForwarded &&
        messageModel.messageContentType != MessageContentType.sticker &&
        canEditZenoraMessage(
          isOwnMessage: isCurrentUserAuthor,
          chatType: chat!.type,
          isSavedMessages: chat!.isSavedMessages,
          isSiteAdmin: currentUser?.isAdmin ?? false,
          isRoomOwner: chat!.isOwner,
          canEditMessages: chat!.canEditMessages,
        );
    final canPinMessage = chat != null &&
        (int.tryParse(messageModel.id ?? '') ?? 0) > 0 &&
        canPinZenoraMessage(
          chatType: chat!.type,
          isSiteAdmin: currentUser?.isAdmin ?? false,
          isRoomOwner: chat!.isOwner,
          canPinMessages: chat!.canPinMessages,
        );
    final canViewSenderProfile = !isCurrentUserAuthor &&
        chat?.type != ChatType.channel &&
        (int.tryParse(messageModel.senderId) ?? 0) > 0;
    final canStartPrivateChat = !isCurrentUserAuthor &&
        chat?.type == ChatType.group &&
        (int.tryParse(messageModel.senderId) ?? 0) > 0;

    void showMenuNotice(String message, {bool isError = false}) {
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            behavior: SnackBarBehavior.floating,
            backgroundColor: isError ? const Color(0xFF9B3535) : null,
          ),
        );
    }

    Future<String> resolveMessageMediaPath() async {
      String? localPath;
      String? rawUrl;
      String? fileName;
      String? storedName;
      int uploadId = 0;

      final content = messageModel.content;
      if (content is ImageContent) {
        localPath = content.filePath;
        rawUrl = content.downloadUrl ?? content.mediaUrl;
        fileName = content.fileName;
        uploadId = content.uploadId ?? 0;
      } else if (content is VideoContent) {
        localPath = content.filePath;
        rawUrl = content.downloadUrl ?? content.mediaUrl;
        fileName = content.fileName;
        storedName = content.storedName;
        uploadId = content.uploadId ?? 0;
      } else {
        throw StateError('This message does not contain a gallery item.');
      }

      final suppliedPath = (localPath ?? '').trim();
      if (suppliedPath.isNotEmpty) {
        final file = File(suppliedPath);
        if (await file.exists() && await file.length() > 0) {
          return file.path;
        }
      }

      final client = ZenoraApiClient.instance;
      var protectedUrl = '';
      final raw = (rawUrl ?? '').trim();
      if (raw.isNotEmpty) {
        final resolved = client.resolvePublicUrl(raw);
        final uri = Uri.tryParse(resolved);
        protectedUrl = uri != null &&
                uri.path.endsWith('/media_download.php')
            ? resolved
            : client.mediaDownloadUrlFromPublicUrl(raw);
      }
      if (protectedUrl.isEmpty && (storedName ?? '').trim().isNotEmpty) {
        protectedUrl = client.mediaDownloadUrl(storedName);
      }
      if (protectedUrl.isEmpty) {
        throw StateError('The media download URL is unavailable.');
      }

      final safeName = (fileName ?? '').trim().isNotEmpty
          ? fileName!.trim().split('/').last
          : 'zenora-media-${messageModel.id ?? messageModel.localId}';
      final safeRoom = chatId.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
      final safeMessage = (messageModel.id ?? messageModel.localId)
          .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
      return ZenoraMediaTransferManager.instance.download(
        url: protectedUrl,
        fileName: safeName,
        cacheKey:
            'gallery-$safeRoom-$safeMessage-${uploadId > 0 ? uploadId : 0}',
      );
    }

    Future<void> saveMessageMediaToGallery() async {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth && !permission.hasAccess) {
        throw StateError('Allow Zenora chat to access your gallery and try again.');
      }
      final path = await resolveMessageMediaPath();
      final content = messageModel.content;
      final rawFileName = content is ImageContent
          ? content.fileName
          : content is VideoContent
              ? content.fileName
              : null;
      final fileName = (rawFileName ?? '').trim().isNotEmpty
          ? rawFileName!.trim().split('/').last
          : 'Zenora media';
      AssetEntity? saved;
      if (content is ImageContent) {
        saved = await PhotoManager.editor.saveImageWithPath(
          path,
          title: fileName,
        );
      } else if (content is VideoContent) {
        saved = await PhotoManager.editor.saveVideo(
          File(path),
          title: fileName,
        );
      }
      if (saved == null) {
        throw StateError('The media could not be saved to your gallery.');
      }
    }

    Future<String> resolveMessageDocumentPath() async {
      final rawContent = messageModel.content;
      final data = rawContent?.toJson() ?? <String, dynamic>{};
      final document = rawContent is DocumentContent
          ? rawContent
          : DocumentContent(
              filePath: data['filePath']?.toString(),
              fileName: data['fileName']?.toString(),
              mediaUrl: (data['fileUrl'] ?? data['mediaUrl'])?.toString(),
              downloadUrl: data['downloadUrl']?.toString(),
              storedName: data['storedName']?.toString(),
              mime: data['mime']?.toString(),
              sizeBytes: (data['sizeBytes'] as num?)?.toInt(),
            );

      final localPath = (document.filePath ?? '').trim();
      if (localPath.isNotEmpty) {
        final localFile = File(localPath);
        if (await localFile.exists() && await localFile.length() > 0) {
          return localFile.path;
        }
      }

      final client = ZenoraApiClient.instance;
      final rawUrl = (document.downloadUrl ?? document.mediaUrl ?? '').trim();
      var protectedUrl = '';
      if (rawUrl.isNotEmpty) {
        final resolved = client.resolvePublicUrl(rawUrl);
        final uri = Uri.tryParse(resolved);
        protectedUrl = uri != null && uri.path.endsWith('/media_download.php')
            ? resolved
            : client.mediaDownloadUrlFromPublicUrl(rawUrl);
      }
      if (protectedUrl.isEmpty && (document.storedName ?? '').trim().isNotEmpty) {
        protectedUrl = client.mediaDownloadUrl(document.storedName);
      }
      if (protectedUrl.isEmpty) {
        throw StateError('The file download link is unavailable.');
      }

      final rawFileName = (document.fileName ?? '').trim();
      final fileName = rawFileName.isNotEmpty
          ? rawFileName.split('/').last
          : (document.storedName ?? '').split('/').last;
      final messageKey = (messageModel.id ?? messageModel.localId).trim();
      return ZenoraMediaTransferManager.instance.download(
        url: protectedUrl,
        fileName: fileName.isNotEmpty ? fileName : 'Zenora-file',
        // Share the document bubble cache key so an existing or in-flight
        // download is reused instead of transferring the same file twice.
        cacheKey: 'document_${chatId}:$messageKey',
      );
    }

    Future<void> saveMessageDocumentToDownloads() async {
      final rawContent = messageModel.content;
      final data = rawContent?.toJson() ?? <String, dynamic>{};
      final document = rawContent is DocumentContent
          ? rawContent
          : DocumentContent(
              fileName: data['fileName']?.toString(),
              mime: data['mime']?.toString(),
            );
      final path = await resolveMessageDocumentPath();
      final rawFileName = (document.fileName ?? '').trim();
      final fileName = rawFileName.isNotEmpty
          ? rawFileName.split('/').last
          : path.split('/').last;
      await ZenoraDownloadsExportService.instance.saveFile(
        filePath: path,
        fileName: fileName,
        mimeType: document.mime,
      );
    }

    Future<void> saveMessageToSavedMessages() async {
      final controller = ref.read(chattingControllerProvider);
      final savedChat = await controller.ensureSavedMessagesChat();
      final targetId = (savedChat?.id ?? '').trim();
      if (targetId.isEmpty || targetId == chatId) {
        throw StateError('Saved Messages is not available.');
      }
      await controller.forwardMessages(
        sourceRoomId: chatId,
        targetRoomId: targetId,
        messages: <MessageModel>[messageModel],
      );
    }

    Future<void> toggleStickerFavorite() async {
      final repository = StickerRepository();
      final catalog = await repository.loadCatalog();
      final favorites = List<String>.from(catalog.preferences.favorites);
      if (favorites.contains(stickerName)) {
        favorites.remove(stickerName);
      } else {
        favorites.insert(0, stickerName);
      }
      await repository.savePreferences(
        catalog.preferences.copyWith(favorites: favorites),
      );
    }

    Future<void> openSenderPrivateChat() async {
      final sender = await ref
          .read(chatsViewModelProvider.notifier)
          .getUser(messageModel.senderId);
      if (sender == null) throw StateError('The sender profile is unavailable.');
      final signedInUserId = (ref.read(userProvider)?.id ?? '').trim();
      if (signedInUserId.isEmpty) {
        throw StateError('Your account session is unavailable.');
      }
      final opened = await ref.read(homeRemoteRepositoryProvider).openDirectChat(
            currentUserId: signedInUserId,
            otherUser: sender,
          );
      final chats = ref.read(chatsViewModelProvider.notifier);
      final existing = chats.getChatById(opened.id ?? '');
      final targetChat = existing ?? opened;
      if (existing == null) chats.addChat(opened);
      if (!context.mounted) return;
      context.push(
        Routes.chatScreen,
        extra: <dynamic>[targetChat, const <MessageModel>[]],
      );
    }

    void openMessageMenuAt(Offset position) {
      if (onTapOverride != null) {
        onTapOverride!();
        return;
      }
      if (onPress != null) {
        onLongPress(messageModel);
        return;
      }
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      final anchorRect = Rect.fromCenter(
        center: position,
        width: 1,
        height: 1,
      );
      late OverlayEntry overlayEntry;
      overlayEntry = OverlayEntry(
        builder: (_) => FloatingMenuOverlay(
          anchorRect: anchorRect,
          isSentByMe: isCurrentUserAuthor,
          showDelete: canDeleteMessage,
          showPin: canPinMessage,
          showEdit: canEditMessage,
          stickerFavorite: null,
          onSelectMessage: () {
            overlayEntry.remove();
            onLongPress(messageModel);
          },
          quickReactions: reactionPolicy.enabled &&
                  reactionPolicy.canReact &&
                  messageModel.id != null &&
                  onReact != null
              ? reactionPolicy.quickReactionEmojis
              : const <String>[],
          onQuickReact: (emoji) {
            overlayEntry.remove();
            if (reactionPolicy.allows(emoji)) {
              unawaited(onReact!(emoji));
            }
          },
          onMoreReactions: reactionPolicy.enabled &&
                  reactionPolicy.canReact &&
                  onReact != null
              ? () {
                  overlayEntry.remove();
                  unawaited(_openReactionPicker(context));
                }
              : null,
          onDismiss: () => overlayEntry.remove(),
          onReply: () {
            overlayEntry.remove();
            onReply(messageModel);
          },
          onCopy: () {
            overlayEntry.remove();
            if (copyText.isNotEmpty) {
              Clipboard.setData(ClipboardData(text: copyText));
              showMenuNotice('Message copied.');
            }
          },
          onSaveToSavedMessages:
              chat?.isSavedMessages != true &&
                      (int.tryParse(messageModel.id ?? '') ?? 0) > 0
                  ? () {
            overlayEntry.remove();
            unawaited(() async {
              try {
                await saveMessageToSavedMessages();
                showMenuNotice('Saved to Saved Messages.');
              } catch (error) {
                showMenuNotice(
                  'Could not save this message. Please try again.',
                  isError: true,
                );
                debugPrint('Save message to Saved Messages failed: $error');
              }
            }());
                  }
                  : null,
          onSaveToGallery: messageModel.content is ImageContent ||
                  messageModel.content is VideoContent
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await saveMessageMediaToGallery();
                      showMenuNotice('Saved to Gallery.');
                    } catch (error) {
                      showMenuNotice(
                        error is StateError
                            ? error.message.toString()
                            : 'Could not save this media to your gallery.',
                        isError: true,
                      );
                      debugPrint('Save message media to gallery failed: $error');
                    }
                  }());
                }
              : null,
          onSaveToDownloads:
              messageModel.messageContentType == MessageContentType.file
                  ? () {
                      overlayEntry.remove();
                      unawaited(() async {
                        try {
                          await saveMessageDocumentToDownloads();
                          showMenuNotice('Saved to Downloads.');
                        } catch (error) {
                          showMenuNotice(
                            error is StateError
                                ? error.message.toString()
                                : 'Could not save this file to Downloads.',
                            isError: true,
                          );
                          debugPrint('Save message file to Downloads failed: $error');
                        }
                      }());
                    }
                  : null,
          onSaveMusic: messageModel.content is AudioContent &&
                  (messageModel.content as AudioContent).isMusic == true
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      final audio = messageModel.content as AudioContent;
                      final track = ZenoraMusicTrack.fromMessage(
                        roomId: chatId,
                        messageId: messageModel.id ?? messageModel.localId,
                        content: audio,
                      );
                      await ZenoraMusicExportService.instance.saveTrack(track);
                      showMenuNotice('Music saved to your device.');
                    } catch (error) {
                      showMenuNotice(
                        'Could not save this music. Please try again.',
                        isError: true,
                      );
                      debugPrint('Save message music failed: $error');
                    }
                  }());
                }
              : null,
          onToggleFavoriteSticker: isStickerMessage
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await toggleStickerFavorite();
                      showMenuNotice(
                        'Sticker favorites updated.',
                      );
                    } catch (error) {
                      showMenuNotice(
                        'Could not update sticker favorites.',
                        isError: true,
                      );
                      debugPrint('Toggle sticker favorite failed: $error');
                    }
                  }());
                }
              : null,
          onViewProfile: canViewSenderProfile
              ? () {
                  overlayEntry.remove();
                  context.push(
                    Routes.userProfile,
                    extra: messageModel.senderId,
                  );
                }
              : null,
          onStartPrivateChat: canStartPrivateChat
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await openSenderPrivateChat();
                    } catch (error) {
                      showMenuNotice(
                        'Could not open a private conversation.',
                        isError: true,
                      );
                      debugPrint('Start private chat from message failed: $error');
                    }
                  }());
                }
              : null,
          onForward: () {
            overlayEntry.remove();
            unawaited(openForwardDestination(
              context: context,
              ref: ref,
              sourceRoomId: chatId,
              messages: <MessageModel>[messageModel],
            ));
          },
          onSaveGif: messageModel.content is GIFContent &&
                  ((messageModel.content as GIFContent).uploadId ?? 0) > 0
              ? () {
                  overlayEntry.remove();
                  unawaited(() async {
                    try {
                      await ZenoraApiClient.instance.saveGifToLibrary(
                        (messageModel.content as GIFContent).uploadId!,
                      );
                      showMenuNotice('GIF saved to your collection.');
                    } catch (error) {
                      showMenuNotice(
                        'Could not save this GIF. Please try again.',
                        isError: true,
                      );
                      debugPrint('GIF save from message failed: $error');
                    }
                  }());
                }
              : null,
          onPin: () {
            overlayEntry.remove();
            onPin(messageModel);
          },
          onEdit: () {
            overlayEntry.remove();
            onEdit(messageModel);
          },
          onDelete: () {
            overlayEntry.remove();
            unawaited(() async {
              final scope = await showZenoraMessageDeleteDialog(
                context: context,
                messageCount: 1,
                isPrivateChat: chat?.type == ChatType.private &&
                    chat?.isSavedMessages != true,
                isSavedMessages: chat?.isSavedMessages == true,
                counterpartName: chat?.title ?? 'this person',
              );
              if (scope == null || !context.mounted) return;

              final serverId = int.tryParse(messageModel.id ?? '') ?? 0;
              if (serverId <= 0) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text(
                        'This message is still syncing. Wait until it is sent before deleting.',
                      ),
                    ),
                  );
                return;
              }

              try {
                await ref
                    .read(chattingControllerProvider)
                    .deleteMessages(
                      roomId: chatId,
                      messages: <MessageModel>[messageModel],
                      deleteScope: scope,
                    );
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Could not delete message. Please try again.',
                      ),
                    ),
                  );
                }
                debugPrint('Delete message failed: $error');
              }
            }());
          },
          pinned: messageModel.isPinned,
          showCopy: copyText.isNotEmpty,
          showGroupReaders: chat?.type == ChatType.group &&
              isSentByMe &&
              (int.tryParse(messageModel.id ?? '') ?? 0) > 0,
          readByCount: messageModel.readByCount,
          onViewReaders: () {
            overlayEntry.remove();
            unawaited(_showGroupMessageReaders(
              context,
              roomId: int.tryParse(chatId) ?? 0,
              messageId: int.tryParse(messageModel.id ?? '') ?? 0,
              readByCount: messageModel.readByCount,
            ));
          },
        ),
      );
      Overlay.of(context).insert(overlayEntry);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) => tapPosition = details.globalPosition,
      onDoubleTap: onPress == null &&
              reactionPolicy.canReact &&
              reactionPolicy.allows('❤️') &&
              onReact != null &&
              int.tryParse(messageModel.id ?? '') != null
          ? () => unawaited(onReact!('❤️'))
          : null,
      onSecondaryTapUp: (details) =>
          openMessageMenuAt(details.globalPosition),
      onLongPressStart: selectionGestureManagedByParent
          ? null
          : (details) {
              if (onPress != null) {
                onLongPress(messageModel);
              } else {
                openMessageMenuAt(details.globalPosition);
              }
            },
      onTap: onTapOverride ??
          (onPress == null
              ? () {
                  final fallbackPosition = bubbleAnchorContext == null
                      ? Offset.zero
                      : () {
                          final renderObject =
                              bubbleAnchorContext!.findRenderObject();
                          return renderObject is RenderBox &&
                                  renderObject.hasSize
                              ? renderObject.localToGlobal(
                                  renderObject.size.center(Offset.zero),
                                )
                              : Offset.zero;
                        }();
                  openMessageMenuAt(tapPosition ?? fallbackPosition);
                }
              : () => onLongPress(messageModel)),
      child: Align(
        alignment: messageAlignment,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              isSentByMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [

            Container(
          margin: EdgeInsets.only(
            top: isBubbleGroupStart ? 2 : 0,
            bottom: isBubbleGroupEnd ? 2 : 0,
          ),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75,
          ),
          key: ValueKey<String>(
            // Keep the media subtree mounted when an optimistic local message
            // receives its server ID, so a playing GIF does not restart.
            'message-bubble-$chatId-${messageModel.localId.isNotEmpty ? messageModel.localId : (messageModel.id ?? keyValue.toString())}',
          ),
          child: ZenoraSwipeToReplyBubble(
            child: ZenoraMessageBubbleSurface(
            color: !isSentByMe && !noBackGround ? themeColors.incomingBubble : null,
            gradient: bubbleGradient,
            repaint: bubbleRepaint,
            shape: bubbleShape,
            child: Padding(
              padding: isVideoNote
                  ? EdgeInsets.zero
                  : EdgeInsets.symmetric(
                      horizontal: mediaMessage ? 3 : 12,
                      vertical: mediaMessage ? 3 : 7,
                    ),
              child: Builder(
                builder: (bubbleContext) {
              bubbleAnchorContext = bubbleContext;
              final showChannelComments = showExtention &&
                  chat?.type == ChatType.channel &&
                  messageModel.parentMessage == null &&
                  !isForwarded &&
                  messageModel.channelCommentsGroupRoomId > 0 &&
                  messageModel.channelCommentsRootMessageId > 0;
              // Text messages need one shared intrinsic content width so the
              // sender heading and bidi body align against the real bubble edges.
              // Other message types keep their previous shrink-wrap behavior.
              final Widget nonForwardedMetadata =
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isPinned) ...[
                            Transform.rotate(
                              angle: 45 * (3.141592653589793 / 180),
                              child: Icon(
                                Icons.push_pin_rounded,
                                size: 12,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          if (isEdited) ...[
                            Text(
                              "edited",
                              style: TextStyle(
                                fontSize: 11,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          if (chat?.type == ChatType.channel ||
                              messageModel.viewCount > 0) ...[
                            Icon(
                              Icons.remove_red_eye_outlined,
                              size: 12,
                              color: metadataColor,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              messageModel.viewCount.toString(),
                              style: TextStyle(
                                fontSize: 10,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            key: ValueKey(
                              '$keyValue${MessageKeys.messageTimePostfix.value}',
                            ),
                            formatTimestamp(messageModel.timestamp),
                            style: TextStyle(
                              fontSize: 11,
                              color: metadataColor,
                            ),
                          ),
                          if (isSentByMe) ...[
                            const SizedBox(width: 4),
                            Icon(
                              key: ValueKey(
                                '$keyValue${MessageKeys.messageStatusPostfix.value}',
                              ),
                              messageState,
                              size: 12,
                              color: messageModel.hasReadReceipt
                                  ? const Color(0xFF4DA3FF)
                                  : metadataColor,
                            ),
                          ],
                        ],
                      ),
                    );
              final bubbleColumn = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: (isForwarded || isTextMessage)
                    ? CrossAxisAlignment.stretch
                    : showInfo && !isSentByMe
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.end,
                children: [
                  if (!isTextMessage &&
                      !mediaMessage &&
                      messageModel.messageContentType != MessageContentType.sticker &&
                      !isVideoNote)
                    IntrinsicWidth(
                      child: SenderNameWidget(
                        keyValue,
                        nameColor,
                        showInfo: showInfo,
                        isSentByMe: isSentByMe,
                        userId: messageModel.senderId,
                        senderDisplayName:
                            messageModel.searchSenderDisplayName,
                        physicalLeftAlignment: true,
                        isGroup: chat?.type == ChatType.group &&
                            !messageModel.isChannelGroupMirror,
                        isChannelGroupMirror:
                            messageModel.isChannelGroupMirror,
                        roomId: int.tryParse(chatId) ?? 0,
                      ),
                    ),
                  if (isForwarded)
                    Align(
                      key: ValueKey<String>(
                        'forward-header-$chatId-${messageModel.id ?? messageModel.localId}',
                      ),
                      alignment: Alignment.centerLeft,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: canOpenForwardSource
                              ? () => unawaited(openForwardSourceMessage(
                                    context: context,
                                    ref: ref,
                                    message: messageModel,
                                  ))
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  FontAwesomeIcons.share,
                                  size: 12,
                                  color: metadataColor,
                                ),
                                const SizedBox(width: 6),
                                FutureBuilder<Uint8List?>(
                                  future: forwardOrigin != null &&
                                          forwardOrigin.avatarPath.isNotEmpty
                                      ? ZenoraApiClient.instance.downloadAvatarBytes(
                                          forwardOrigin.avatarPath,
                                        )
                                      : null,
                                  builder: (context, snapshot) {
                                    final bytes = snapshot.data;
                                    final initial = forwardName.isNotEmpty
                                        ? forwardName.substring(0, 1).toUpperCase()
                                        : '?';
                                    return CircleAvatar(
                                      radius: 12,
                                      backgroundColor: themeColors.incomingBubble,
                                      backgroundImage: bytes != null
                                          ? MemoryImage(bytes)
                                          : null,
                                      child: bytes == null
                                          ? Text(
                                              initial,
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: bubbleTextColor,
                                              ),
                                            )
                                          : null,
                                    );
                                  },
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  fit: FlexFit.loose,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Forwarded from',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: metadataColor,
                                          height: 1.1,
                                        ),
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            fit: FlexFit.loose,
                                            child: Text(
                                              forwardName.isEmpty ? 'Unknown' : forwardName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: bubbleTextColor,
                                                height: 1.2,
                                              ),
                                            ),
                                          ),
                                          if (forwardOrigin?.isVerified == true) ...[
                                            const SizedBox(width: 3),
                                            Icon(
                                              Icons.verified_rounded,
                                              size: 12,
                                              color: Theme.of(context).colorScheme.primary,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (canOpenForwardSource)
                                  Icon(
                                    Icons.north_west_rounded,
                                    size: 12,
                                    color: metadataColor,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (!isTextMessage &&
                      (parentMessage != null ||
                          messageModel.replyPreview?.isNotEmpty == true))
                    ParentMessage(
                      parentMessage: parentMessage,
                      replyPreview: messageModel.replyPreview,
                      onTap: _replyPreviewTap(),
                      accentColor: _replyPreviewAccentColor(),
                      useIdentityAccent: _useReplyPreviewIdentityAccent,
                      isOutgoing: isSentByMe,
                    ),
                  Builder(
                    builder: (mediaContext) {
                      final media = _createMessageTile(
                        mediaContext,
                        messageModel.messageContentType,
                        keyValue,
                        ref,
                        messageModel.isAppropriate
                            ? text
                            : 'This message has inappropriate content.',
                      );
                      if (!isVisualMediaMessage) return media;
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          children: [
                            media,
                            if (showMediaStatusOverlay)
                              PositionedDirectional(
                                end: 6,
                                bottom: 6,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(.48),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isPinned) ...[
                                          Transform.rotate(
                                            angle: 45 * (3.141592653589793 / 180),
                                            child: const Icon(Icons.push_pin_rounded, size: 11, color: Colors.white),
                                          ),
                                          const SizedBox(width: 3),
                                        ],
                                        if (isEdited) ...[
                                          const Text(
                                            'edited',
                                            style: TextStyle(color: Colors.white70, fontSize: 9),
                                          ),
                                          const SizedBox(width: 3),
                                        ],
                                        if (chat?.type == ChatType.channel || messageModel.viewCount > 0) ...[
                                          const Icon(Icons.remove_red_eye_outlined, size: 11, color: Colors.white),
                                          const SizedBox(width: 2),
                                          Text(
                                            messageModel.viewCount.toString(),
                                            style: const TextStyle(color: Colors.white, fontSize: 9),
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          formatTimestamp(messageModel.timestamp),
                                          style: const TextStyle(color: Colors.white, fontSize: 10),
                                        ),
                                        if (isSentByMe) ...[
                                          const SizedBox(width: 4),
                                          Icon(
                                            messageState,
                                            size: 12,
                                            color: messageModel.hasReadReceipt
                                                ? const Color(0xFF4DA3FF)
                                                : Colors.white,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (isTextMessage && !isForwarded)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _buildReactionBar(context),
                    )
                  else
                    _buildReactionBar(context),
                  if (reactionPolicy.enabled &&
                      messageModel.reactions.isNotEmpty &&
                      int.tryParse(messageModel.id ?? '') != null)
                    const SizedBox(height: 18),
                  if (isForwarded)
                    Align(
                      alignment: Alignment.centerRight,
                      child:
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isPinned) ...[
                              Transform.rotate(
                                angle: 45 * (3.141592653589793 / 180),
                                child: Icon(
                                 Icons.push_pin_rounded,
                                 size: 12,
                                 color: metadataColor,
                               ),
                              ),
                              const SizedBox(width: 2),
                            ],
                            if (isEdited) ...[
                              Text(
                                "edited",
                                style: TextStyle(
                                  fontSize: 11,
                                  color: metadataColor,
                                ),
                              ),
                              const SizedBox(width: 2),
                            ],
                            if (chat?.type == ChatType.channel ||
                                messageModel.viewCount > 0) ...[
                              Icon(Icons.remove_red_eye_outlined,
                                size: 12,
                                color: metadataColor,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                messageModel.viewCount.toString(),
                                style: TextStyle(fontSize: 10, color: metadataColor,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              key: ValueKey(
                                '$keyValue${MessageKeys.messageTimePostfix.value}',
                              ),
                              formatTimestamp(messageModel.timestamp),
                              style: TextStyle(
                                fontSize: 11,
                                color: metadataColor,
                              ),
                            ),
                            if (isSentByMe) ...[
                              const SizedBox(width: 4),
                              Icon(
                                key: ValueKey(
                                  '$keyValue${MessageKeys.messageStatusPostfix.value}',
                                ),
                                messageState,
                                size: 12,
                                color: messageModel.hasReadReceipt
                                    ? const Color(0xFF4DA3FF)
                                    : metadataColor,
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else if (isTextMessage)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: nonForwardedMetadata,
                    )
                  else if (!showMediaStatusOverlay)
                    nonForwardedMetadata,
                  if (showChannelComments)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AnnouncementExtenstion(
                        key: ValueKey<String>(
                          'channel-comments-$chatId-${messageModel.id ?? messageModel.localId}',
                        ),
                        isSentByMe: isSentByMe,
                        message: messageModel,
                        thread: thread,
                        chatId: chatId,
                        chatModel: chat,
                      ),
                    ),
                ],
              );
              return (isForwarded || isTextMessage)
                  ? IntrinsicWidth(child: bubbleColumn)
                  : bubbleColumn;
                },
              ),
            ),
          ),
          ),
        ),
            if (inlineRows.isNotEmpty &&
                chat?.accountType == 'bot' &&
                (int.tryParse(chatId) ?? 0) > 0 &&
                (int.tryParse(messageModel.id ?? '') ?? 0) > 0)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  top: 3,
                  start: 2,
                  end: 2,
                  bottom: 3,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.75,
                  ),
                  child: StickerBotInlineKeyboard(
                    rows: inlineRows,
                    onPressed: (data) async {
                      await ZenoraApiClient.instance.stickerBotCallback(
                        roomId: int.parse(chatId),
                        messageId: int.parse(messageModel.id!),
                        data: data,
                      );
                      await ref
                          .read(chattingControllerProvider)
                          .syncNewMessages(
                            chatId: chatId,
                            forceRefresh: true,
                          );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _createMessageTile(
      BuildContext context, MessageContentType contentType, keyValue, ref, String text) {
    final bool isVoiceMessage =
        contentType == MessageContentType.audio &&
        messageModel.content is AudioContent &&
        (messageModel.content as AudioContent).isMusic != true;
    final bool isForwardedMessage = messageModel.isForward ||
        messageModel.forwardedFromMessageId > 0 ||
        messageModel.forwardOrigin != null;
    final bool showVoiceStatus = isVoiceMessage &&
        !isForwardedMessage &&
        !messageModel.isEdited &&
        chat?.type != ChatType.channel &&
        messageModel.viewCount == 0 &&
        messageModel.reactions.isEmpty;
    final IconData voiceMessageState = getMessageStateIcon(messageModel);

    switch (contentType) {
      case MessageContentType.text || MessageContentType.link:
        return textMessage(
          context,
          keyValue,
          ref,
          text,
        );
      case MessageContentType.image:
        final imageContent = messageModel.content;
        if (imageContent is ImageContent) {
          return ZenoraPhotoMessageWidget(
            content: imageContent,
            messageKey: messageModel.id ?? messageModel.localId,
            senderName: isSentByMe
                ? 'You'
                : messageModel.senderId,
            timestamp: messageModel.timestamp,
            roomId: int.tryParse(chatId) ?? 0,
            messageId: int.tryParse(messageModel.id ?? '') ?? 0,
            onDownloadTap: onDownloadTap,
            onMediaItemDownloaded: onMediaItemDownloaded,
            autoDownloadEligible: autoDownloadEligible,
            isUploading: imageContent.isUploading,
            uploadProgress: imageContent.uploadProgress,
            uploadFailed: imageContent.uploadFailed,
            uploadingMediaIndex: imageContent.uploadingMediaIndex,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelPhotoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryPhotoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onForward: () {
              unawaited(openForwardDestination(
                context: context,
                ref: ref,
                sourceRoomId: chatId,
                messages: <MessageModel>[messageModel],
              ));
            },
          );
        }
        return ImageMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: imageContent?.toJson()["filePath"],
          fileName: imageContent?.toJson()["fileName"],
          url: imageContent?.toJson()["imageUrl"],
          caption: imageContent?.toJson()["caption"],
        );
      case MessageContentType.video:
        final content = messageModel.content;
        if (content is VideoContent && content.isVideoNote) {
          final videoNoteMessageId = (messageModel.id ?? '').trim().isNotEmpty
              ? messageModel.id!.trim()
              : messageModel.localId.trim();
          return VideoNotePlayerWidget(
            filePath: content.filePath,
            fileName: content.fileName,
            downloadUrl: content.downloadUrl,
            thumbnailUrl: content.thumbnailUrl,
            duration: content.duration,
            caption: content.caption,
            messageKey: '$chatId:$videoNoteMessageId',
            roomId: chatId,
            messageId: videoNoteMessageId,
            uploadId: content.uploadId ?? 0,
            sizeBytes: content.sizeBytes ?? 0,
            autoDownloadEligible: autoDownloadEligible,
            isUploading: content.isUploading,
            uploadProgress: content.uploadProgress,
            uploadFailed: content.uploadFailed,
            uploadError: content.uploadError,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVideoNoteUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVideoNoteUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onDownloadTap: onDownloadTap,
          );
        }
        if (content is VideoContent) {
          return ZenoraVideoMessageWidget(
            content: content,
            messageKey: messageModel.id ?? messageModel.localId,
            roomId: int.tryParse(chatId) ?? 0,
            messageId: int.tryParse(messageModel.id ?? '') ?? 0,
            senderName: isSentByMe ? 'You' : messageModel.senderId,
            timestamp: messageModel.timestamp,
            onDownloadTap: onDownloadTap,
            onMediaDownloaded: onMediaItemDownloaded,
            autoDownloadEligible: autoDownloadEligible,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVideoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVideoMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onForward: () {
              unawaited(openForwardDestination(
                context: context,
                ref: ref,
                sourceRoomId: chatId,
                messages: <MessageModel>[messageModel],
              ));
            },
          );
        }
        return VideoPlayerWidget(
          onDownloadTap: onDownloadTap,
          filePath: content?.toJson()["filePath"],
          fileName: content?.toJson()["fileName"],
          url: content?.toJson()["videoUrl"],
        );
      case MessageContentType.audio:
        final audioContent = messageModel.content;
        if (audioContent is AudioContent && audioContent.isMusic == true) {
          return ZenoraMusicMessageWidget(
            roomId: chatId,
            messageId: messageModel.id ?? messageModel.localId,
            isSentByMe: isSentByMe,
            autoDownloadEligible: autoDownloadEligible,
            uploadId: audioContent.uploadId ?? 0,
            highlightSelection: highlightedUploadId != null &&
                audioContent.uploadId == highlightedUploadId,
            title: audioContent.title ?? '',
            artist: audioContent.artist ?? '',
            album: audioContent.album ?? '',
            artworkUrl: audioContent.artworkUrl ?? '',
            artworkPath: audioContent.artworkPath,
            duration: audioContent.duration ?? 0,
            filePath: audioContent.filePath,
            fileName: audioContent.fileName ?? 'music.audio',
            downloadUrl: (audioContent.downloadUrl ?? '').trim().isNotEmpty
                ? audioContent.downloadUrl!
                : (audioContent.mediaUrl == null
                    ? ''
                    : ZenoraApiClient.instance.mediaDownloadUrlFromPublicUrl(
                        audioContent.mediaUrl)),
            mime: audioContent.mime ?? 'audio/mpeg',
            sizeBytes: audioContent.sizeBytes ?? 0,
            isUploading: audioContent.isUploading,
            uploadProgress: audioContent.uploadProgress,
            uploadFailed: audioContent.uploadFailed,
            uploadError: audioContent.uploadError,
            onCancelUpload: () => ref.read(chattingControllerProvider).cancelVoiceMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onRetryUpload: () => ref.read(chattingControllerProvider).retryVoiceMessageUpload(
              chatId: chatId,
              localMessageId: messageModel.localId,
            ),
            onDownloadTap: onDownloadTap,
          );
        }
        final voiceMessageId = (messageModel.id ?? '').trim().isNotEmpty
            ? messageModel.id!.trim()
            : messageModel.localId.trim();
        return ZenoraVoiceMessageWidget(
          roomId: chatId,
          messageId: voiceMessageId,
          messageTimestamp: formatTimestamp(messageModel.timestamp),
          isPinned: messageModel.isPinned,
          isSentByMe: isSentByMe,
          autoDownloadEligible: autoDownloadEligible,
          messageState: voiceMessageState,
          hasReadReceipt: messageModel.hasReadReceipt,
          showMessageStatus: showVoiceStatus,
          duration: audioContent is AudioContent ? audioContent.duration : null,
          sizeBytes: audioContent is AudioContent ? (audioContent.sizeBytes ?? 0) : 0,
          filePath: audioContent?.toJson()["filePath"],
          fileName: audioContent?.toJson()["fileName"],
          url: audioContent is AudioContent ? audioContent.downloadUrl : null,
          isUploading: audioContent is AudioContent && audioContent.isUploading,
          uploadProgress: audioContent is AudioContent ? audioContent.uploadProgress : 0,
          uploadFailed: audioContent is AudioContent && audioContent.uploadFailed,
          uploadError: audioContent is AudioContent ? audioContent.uploadError : null,
          onCancelUpload: () => ref.read(chattingControllerProvider).cancelVoiceMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onRetryUpload: () => ref.read(chattingControllerProvider).retryVoiceMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onDownloadTap: onDownloadTap,
        );
      case MessageContentType.file:
        final document = messageModel.content is DocumentContent
            ? messageModel.content as DocumentContent
            : DocumentContent(
                filePath: messageModel.content?.toJson()['filePath']?.toString(),
                fileName: messageModel.content?.toJson()['fileName']?.toString(),
                mediaUrl: messageModel.content?.toJson()['fileUrl']?.toString(),
              );
        return DocumentMessageWidget(
          messageKey: '$chatId:${messageModel.id ?? messageModel.localId}',
          isSentByMe: isSentByMe,
          onDownloadTap: onDownloadTap,
          filePath: document.filePath,
          url: document.downloadUrl ?? document.mediaUrl,
          fileName: document.fileName,
          sizeBytes: document.sizeBytes,
          autoDownloadEligible: autoDownloadEligible,
          isUploading: document.isUploading,
          uploadProgress: document.uploadProgress,
          uploadFailed: document.uploadFailed,
          uploadError: document.uploadError,
          onCancelUpload: () => ref.read(chattingControllerProvider).cancelDocumentMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          onRetryUpload: () => ref.read(chattingControllerProvider).retryDocumentMessageUpload(
            chatId: chatId,
            localMessageId: messageModel.localId,
          ),
          openOptions: () {},
        );
      case MessageContentType.sticker:
        return StickerMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: messageModel.content?.toJson()["filePath"],
          url: messageModel.content?.toJson()["stickerUrl"],
          stickerName: messageModel.content?.toJson()["stickerName"] ?? '',
          previewUrl: (messageModel.content is StickerContent
                  ? (messageModel.content as StickerContent).previewUrl
                  : null) ??
              stickerPreviewUrlFromMediaUrl(messageModel.content?.getMediaURL()),
          onOpenPack: () {
            final stickerName =
                (messageModel.content?.toJson()["stickerName"] ?? '').toString();
            if (stickerName.trim().isEmpty) return;
            unawaited(StickerPackSheet.show(
              context: context,
              stickerName: stickerName,
              onSendSticker: (selectedSticker) {
                return ref.read(chattingControllerProvider).sendStickerMessage(
                  chatId: chatId,
                  stickerName: selectedSticker,
                );
              },
            ));
          },
        );
      case MessageContentType.GIF:
        final gifContent = messageModel.content;
        if (gifContent is GIFContent) {
          return GifMessageWidget(
            filePath: gifContent.filePath,
            fileName: gifContent.fileName ?? 'GIF',
            url: gifContent.mediaUrl ?? '',
            mime: gifContent.mime ?? '',
            downloadUrl: gifContent.downloadUrl,
            thumbnailUrl: gifContent.thumbnailUrl,
            uploadId: gifContent.uploadId ?? 0,
            sizeBytes: gifContent.sizeBytes ?? 0,
            gifWidth: gifContent.gifWidth ?? 0,
            gifHeight: gifContent.gifHeight ?? 0,
            autoDownload: messageModel.id == null,
            autoDownloadEligible: autoDownloadEligible,
            onDownloaded: onDownloadTap,
          );
        }
        return const SizedBox.shrink();
      default:
        return const SizedBox.shrink();
    }
  }
}
