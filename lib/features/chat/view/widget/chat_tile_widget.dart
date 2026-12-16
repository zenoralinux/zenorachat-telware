import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/highlight_text_widget.dart';
import 'package:telware_cross_platform/features/auth/view/widget/confirmation_dialog.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/user/view/widget/avatar_generator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/saved_messages_avatar.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/unread_count_badge.dart';

String _typingPreviewLabel(String rawText, {required bool isGroupChat}) {
  var namesText = rawText.trim();
  const suffixes = <String>[
    ' are typing...', ' are typing…', ' are typing',
    ' is typing...', ' is typing…', ' is typing',
    ' در حال نوشتن...', ' در حال نوشتن…', ' در حال نوشتن',
    ' درحال نوشتن...', ' درحال نوشتن…', ' درحال نوشتن',
  ];
  for (final suffix in suffixes) {
    if (namesText.toLowerCase().endsWith(suffix.toLowerCase())) {
      namesText = namesText.substring(0, namesText.length - suffix.length).trim();
      break;
    }
  }
  if (!isGroupChat) {
    return namesText.isEmpty ? 'is typing' : namesText + ' is typing';
  }
  // Match the web list label for more than two typers: 
  // "Ali, Sara and 2 others are typing...".
  final othersMatch = RegExp(
    r'^(.+),\s*(.+)\s+and\s+(\d+\s+others)$',
    caseSensitive: false,
  ).firstMatch(namesText);
  if (othersMatch != null) {
    return othersMatch.group(1)! + ', ' +
        othersMatch.group(2)! + ' and ' +
        othersMatch.group(3)! + ' are typing';
  }
  final names = namesText
      .split(RegExp(r'\s+(?:and|و|،|,)\s+', caseSensitive: false))
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .take(2)
      .toList(growable: false);
  if (names.isEmpty) return 'is typing';
  if (names.length == 1) return names.first + ' is typing';
  return names[0] + ' and ' + names[1] + ' are typing';
}
class ChatTileWidget extends ConsumerStatefulWidget {
  const ChatTileWidget({
    super.key,
    required this.chatModel,
    required this.displayMessage,
    required this.sentByUser,
    required this.senderID,
    this.highlights = const [],
    this.titleHighlights = const [],
    this.showDivider = true,
    required this.onChatSelected,
    this.isMessageDisplayed = true,
    this.isForwarding = false,
    this.openMessageId,
    this.onChatSelectedWithMessage,
    this.forceSelectionCallback = false,
    this.senderNameOverride,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onChatLongPressed,
  });

  final ChatModel chatModel;
  final MessageModel displayMessage;
  final String senderID;
  final bool showDivider;
  final bool sentByUser;
  final Function(ChatModel) onChatSelected;
  final bool isMessageDisplayed;
  final bool isForwarding;
  final String? openMessageId;
  final Function(ChatModel, String)? onChatSelectedWithMessage;
  final bool forceSelectionCallback;
  final String? senderNameOverride;
  final bool isSelectionMode;
  final bool isSelected;
  final ValueChanged<ChatModel>? onChatLongPressed;

  final List<MapEntry<int, int>> highlights;
  final List<MapEntry<int, int>> titleHighlights;

  @override
  ConsumerState<ChatTileWidget> createState() => _ChatTileWidget();
}

class _ChatTileWidget extends ConsumerState<ChatTileWidget> {
  // create getter
  late ChatModel chatModel;
  late MessageModel displayMessage;
  late String senderID;
  late bool sentByUser;
  late bool showDivider;
  String _resolvedSenderName = 'Unknown sender';

  @override
  void initState() {
    super.initState();
    chatModel = widget.chatModel;
    displayMessage = widget.displayMessage;
    senderID = widget.senderID;
    sentByUser = widget.sentByUser;
    showDivider = widget.showDivider;
    _resolvedSenderName = _initialSenderName();
    _resolveSenderName();
  }

  @override
  void didUpdateWidget(covariant ChatTileWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatModel != widget.chatModel ||
        oldWidget.displayMessage != widget.displayMessage ||
        oldWidget.senderID != widget.senderID ||
        oldWidget.sentByUser != widget.sentByUser ||
        oldWidget.showDivider != widget.showDivider) {
      chatModel = widget.chatModel;
      displayMessage = widget.displayMessage;
      senderID = widget.senderID;
      sentByUser = widget.sentByUser;
      showDivider = widget.showDivider;
    }

    if (oldWidget.senderID != widget.senderID ||
        oldWidget.senderNameOverride != widget.senderNameOverride) {
      _resolvedSenderName = _initialSenderName();
      _resolveSenderName();
    }
  }

  String? _normalizedName(String? value) {
    final name = value?.trim() ?? '';
    return name.isEmpty || name.toLowerCase() == 'unknown sender'
        ? null
        : name;
  }

  String? _userDisplayName(UserModel? user) {
    if (user == null) return null;
    return _normalizedName(user.screenFirstName) ??
        _normalizedName(user.username);
  }

  String _initialSenderName() {
    final override = _normalizedName(widget.senderNameOverride);
    if (override != null) return override;

    final currentUser = ref.read(userProvider);
    if (currentUser?.id == widget.senderID) {
      return _userDisplayName(currentUser) ?? 'Unknown sender';
    }

    final cachedUser = ref
        .read(chatsViewModelProvider.notifier)
        .getOtherUsers()[widget.senderID];
    return _userDisplayName(cachedUser) ?? 'Unknown sender';
  }

  Future<void> _resolveSenderName() async {
    // A server-provided name is authoritative and avoids an unnecessary
    // profile request. Cached names are also rendered synchronously above.
    if (_normalizedName(widget.senderNameOverride) != null) return;
    final requestedSenderId = widget.senderID.trim();
    if (requestedSenderId.isEmpty) return;

    try {
      final sender = await ref
          .read(chatsViewModelProvider.notifier)
          .getUser(requestedSenderId);
      if (!mounted ||
          widget.senderID != requestedSenderId ||
          _normalizedName(widget.senderNameOverride) != null) {
        return;
      }
      final resolvedName = _userDisplayName(sender);
      if (resolvedName == null || resolvedName == _resolvedSenderName) return;
      setState(() => _resolvedSenderName = resolvedName);
    } catch (_) {
      // Keep the visible fallback row. Sender lookup failures must not hide
      // the message result or turn the complete tile into a skeleton.
    }
  }

  String _getDisplayText(MessageContentType displayMessageContentType) {
    if (chatModel.draft?.isNotEmpty ?? false) {
      return chatModel.draft!;
    }
    if (!displayMessage.isAppropriate) {
      return 'This message has inappropriate content.';
    }

    final content = displayMessage.content;
    switch (displayMessageContentType) {
      case MessageContentType.text:
        return content?.getContent() ?? '';
      case MessageContentType.image:
        if (content is ImageContent &&
            (displayMessage.mediaAttachmentCount > 1 ||
                (content.mediaItems?.length ?? 0) > 1)) {
          final caption = (content.caption ?? '').trim();
          return caption.isEmpty ? 'Album' : 'Album: $caption';
        }
        final photoCaption = content is ImageContent
            ? (content.caption ?? '').trim()
            : '';
        return photoCaption.isEmpty ? 'Photo' : 'Photo: $photoCaption';
      case MessageContentType.video:
        if (content is VideoContent && content.isVideoNote) {
          return 'Video message';
        }
        final videoCaption = content is VideoContent
            ? (content.caption ?? '').trim()
            : '';
        return videoCaption.isEmpty ? 'Video' : 'Video: $videoCaption';
      case MessageContentType.audio:
        if (content is AudioContent && content.isMusic == true) {
          final title = (content.title ?? '').trim();
          final artist = (content.artist ?? '').trim();
          final metadata = <String>[
            if (title.isNotEmpty) title,
            if (artist.isNotEmpty) artist,
          ];
          return metadata.isEmpty ? '🎧 Music' : '🎧 ${metadata.join(' — ')}';
        }
        return 'Voice message';
      case MessageContentType.file:
        final fileName = (content?.getContent() ?? '').trim();
        return fileName.isEmpty ? 'File' : 'File: $fileName';
      case MessageContentType.sticker:
        return 'Sticker';
      case MessageContentType.emoji:
        return 'Emoji';
      case MessageContentType.GIF:
        return 'GIF';
      case MessageContentType.link:
        return content?.getContent() ?? 'Link';
      default:
        return 'Unknown';
    }
  }

  String _previewThumbnailUrl(Map<String, dynamic> item) {
    for (final key in const <String>[
      'chat_list_thumbnail_url',
      'chat_thumbnail_url',
      'thumbnail_url',
    ]) {
      final value = (item[key] ?? '').toString().trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  Widget? _buildMediaPreview() {
    final content = displayMessage.content;
    if (content == null || !displayMessage.isAppropriate) return null;

    if (content is ImageContent) {
      final items = content.mediaItems ?? const <Map<String, dynamic>>[];
      final albumUrls = items
          .map(_previewThumbnailUrl)
          .where((url) => url.isNotEmpty)
          .toList(growable: false);
      final totalCount = displayMessage.mediaAttachmentCount > albumUrls.length
          ? displayMessage.mediaAttachmentCount
          : albumUrls.length;
      if (totalCount > 1 && albumUrls.isNotEmpty) {
        return ChatListMediaPreview(
          imageUrls: albumUrls,
          totalCount: totalCount,
          size: 18,
        );
      }
      final url = (content.thumbnailUrl ?? content.mediaUrl ?? '').trim();
      if (url.isEmpty) return null;
      return ChatListMediaPreview(imageUrls: <String>[url], size: 18);
    }

    if (content is VideoContent) {
      final url = (content.thumbnailUrl ?? content.mediaUrl ?? '').trim();
      if (url.isEmpty) return null;
      return ChatListMediaPreview(
        imageUrls: <String>[url],
        isCircular: content.isVideoNote,
        size: 18,
      );
    }

    if (content is GIFContent || content is StickerContent) {
      final url = (content.mediaUrl ?? '').trim();
      if (url.isEmpty) return null;
      return ChatListMediaPreview(imageUrls: <String>[url], size: 18);
    }

    return null;
  }

  Widget displayedMessage(
    String keyValue,
    bool hasDraft,
    bool isGroupChat,
    String senderName,
    int unreadCount,
    bool isMentioned,
    bool isMuted,
    MessageContentType displayMessageContentType,
  ) {
    final typingText = chatModel.typingText?.trim() ?? '';
    // A local draft remains primary; otherwise live typing temporarily
    // replaces the stale last-message preview, as in Telegram.
    final isTyping = typingText.isNotEmpty && !hasDraft;
    final typingLabel = _typingPreviewLabel(
      typingText,
      isGroupChat: isGroupChat,
    );
    final previewTextColor = isTyping
        ? Theme.of(context).colorScheme.primary
        : hasDraft ||
                displayMessageContentType == MessageContentType.text ||
                widget.highlights.isNotEmpty
            ? Palette.accentText
            : Palette.accent;
    final mediaPreview =
        (hasDraft || isTyping) ? null : _buildMediaPreview();
    final forwardedFromName = !isTyping && displayMessage.isForward
        ? (displayMessage.forwardedFromName?.trim() ?? '')
        : '';
    final forwardLabel = !isTyping && displayMessage.isForward
        ? (forwardedFromName.isEmpty
            ? 'Forwarded message'
            : 'Forwarded from $forwardedFromName')
        : '';

    return Row(
      children: [
        Expanded(
          child: RichText(
            key: ValueKey(
                "$keyValue${ChatKeys.chatTileDisplayTextPostfix.value}"),
            text: TextSpan(
              style: const TextStyle(
                fontSize: 14,
                fontStyle: FontStyle.italic,
              ),
              children: [
                TextSpan(
                  text: isTyping ? '' : hasDraft
                      ? "Draft: "
                      : !isGroupChat || ref.read(userProvider)?.isAdmin == true
                          ? ""
                          : sentByUser
                              ? "You: "
                              : "$senderName: ",
                  style: TextStyle(
                    color: hasDraft
                        ? Palette.banned
                        : isGroupChat
                            ? Palette.primaryText
                            : Palette.accentText,
                    fontWeight: hasDraft ? FontWeight.bold : null,
                  ),
                ),
                if (forwardLabel.isNotEmpty)
                  TextSpan(
                    text: '$forwardLabel: ',
                    style: const TextStyle(
                      color: Palette.accentText,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                if (mediaPreview != null)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: mediaPreview,
                    ),
                  ),
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: HighlightTextWidget(
                    // Keep the readable actor label independent from the dots.
                    text: isTyping ? typingLabel : _getDisplayText(displayMessageContentType),
                    normalStyle: TextStyle(
                      color: previewTextColor,
                      fontWeight: isTyping ? FontWeight.w500 : null,
                      fontStyle: FontStyle.normal,
                    ),
                    highlightStyle: const TextStyle(
                      color: Palette.primary,
                      backgroundColor: Colors.transparent,
                    ),
                    highlights: widget.highlights,
                    overFlow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
                if (isTyping)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 5),
                      child: ChatListTypingIndicator(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (isMentioned || chatModel.unreadMentionsCount > 0 ||
            chatModel.unreadRepliesCount > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.alternate_email_rounded,
                  key: ValueKey(
                    "$keyValue${ChatKeys.chatTileMentionPostfix.value}",
                  ),
                  size: 17,
                  color: Theme.of(context).colorScheme.primary,
                ),
                if (chatModel.unreadMentionsCount +
                        chatModel.unreadRepliesCount >
                    0) ...[
                  const SizedBox(width: 2),
                  Text(
                    (chatModel.unreadMentionsCount +
                                chatModel.unreadRepliesCount >
                            99)
                        ? '99+'
                        : (chatModel.unreadMentionsCount +
                                chatModel.unreadRepliesCount)
                            .toString(),
                    key: ValueKey("$keyValue-chat-tile-mention-reply-count"),
                    style: const TextStyle(
                      fontSize: 11,
                      color: Palette.accentText,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (chatModel.unreadReactionCount > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 7),
            child: Row(
              key: ValueKey("$keyValue-chat-tile-reaction-notification"),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.favorite_rounded,
                  key: ValueKey("$keyValue-chat-tile-reaction-icon"),
                  size: 15,
                  color: previewTextColor,
                ),
                const SizedBox(width: 2),
                Text(
                  chatModel.unreadReactionCount > 99
                      ? '99+'
                      : chatModel.unreadReactionCount.toString(),
                  key: ValueKey("$keyValue-chat-tile-reaction-count"),
                  style: const TextStyle(
                    fontSize: 11,
                    color: Palette.accentText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        if (unreadCount > 0)
          UnreadCountBadge(
            count: unreadCount,
            isMuted: isMuted,
            textKey: ValueKey(
              "$keyValue${ChatKeys.chatTileDisplayUnreadCountPostfix.value}",
            ),
          )
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Build the complete chat/message row immediately. If the sender is not
    // cached yet, _resolveSenderName updates only the sender label when the
    // asynchronous profile request finishes; the result area never skeletons.
    return _buildResolvedTile(_resolvedSenderName);
  }

  Widget _buildResolvedTile(String senderName) {
    final keyValue = (widget.key as ValueKey).value;
    final imageBytes = chatModel.isSavedMessages ? null : chatModel.photoBytes;
    final hasDraft = chatModel.draft?.isNotEmpty ?? false;
    final isGroupChat = chatModel.type == ChatType.group;
    final unreadCount = _getUnreadMessageCount();
    final isMuted = chatModel.isMuted;
    final isMentioned = chatModel.isMentioned;
    final displayMessageContentType = displayMessage.messageContentType;
    const avatarWidth = 28.0;

    if (widget.isForwarding) {
      return _tileBody(
        keyValue,
        avatarWidth,
        imageBytes,
        isMuted,
        hasDraft,
        isGroupChat,
        senderName,
        unreadCount,
        isMentioned,
        displayMessageContentType,
      );
    }

    return InkWell(
      onTap: () {
        if (widget.isSelectionMode) {
          widget.onChatSelected(chatModel);
          return;
        }
        if (widget.forceSelectionCallback) {
          widget.onChatSelected(chatModel);
          return;
        }
        final screenWidth = MediaQuery.of(context).size.width;
        final targetMessageId = widget.openMessageId?.trim();
        if (targetMessageId != null && targetMessageId.isNotEmpty) {
          final onMessageSelected = widget.onChatSelectedWithMessage;
          if (onMessageSelected != null) {
            onMessageSelected(chatModel, targetMessageId);
            return;
          }
          final roomId = chatModel.id?.trim() ?? '';
          final chats = ref.read(chatsViewModelProvider.notifier);
          final cachedChat = roomId.isEmpty ? null : chats.getChatById(roomId);
          final targetChat = cachedChat ?? chatModel;
          if (cachedChat == null && roomId.isNotEmpty) {
            // History requests require the room in the native cache.
            chats.addChat(targetChat);
          }
          final extra = <String, dynamic>{
            'chat': targetChat,
            'message_id': targetMessageId,
          };
          if (screenWidth > 600) {
            context.pushReplacement(Routes.chatScreen, extra: extra);
          } else {
            context.push(Routes.chatScreen, extra: extra);
          }
          return;
        }
        if (screenWidth > 600) {
          widget.onChatSelected(chatModel);
          return;
        }
        context.push(Routes.chatScreen, extra: chatModel);
      },
      onLongPress: widget.isSelectionMode ? null : () {
        if (widget.onChatLongPressed != null) {
          widget.onChatLongPressed!(chatModel);
          return;
        }
        // Keep the legacy admin filter gesture for instances outside the
        // normal chat list.
        if (ref.read(userProvider)?.isAdmin != true) return;
        filterConfirmationDialog(
          chatModel.isFiltered ? 'UnFilter' : 'Filter',
          chatModel.title,
          chatId: chatModel.id,
        );
      },
      child: _tileBody(
        keyValue,
        avatarWidth,
        imageBytes,
        isMuted,
        hasDraft,
        isGroupChat,
        senderName,
        unreadCount,
        isMentioned,
        displayMessageContentType,
      ),
    );
  }

  Widget _tileBody(
      keyValue,
      double avatarWidth,
      Uint8List? imageBytes,
      bool isMuted,
      bool hasDraft,
      bool isGroupChat,
      String senderName,
      int unreadCount,
      bool isMentioned,
      MessageContentType displayMessageContentType) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      color: widget.isSelected
          ? Palette.accent.withOpacity(0.10)
          : Palette.secondary,
      child: Column(
        children: [
          Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(
                    right: 12.0, left: 12.0, top: 8.0, bottom: 8.0),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      key: ValueKey("$keyValue${ChatKeys.chatAvatarPostfix.value}"),
                      radius: avatarWidth,
                      backgroundImage:
                          imageBytes != null ? MemoryImage(imageBytes) : null,
                      backgroundColor: imageBytes == null ? _avatarFallbackColor() : null,
                      child: imageBytes == null
                          ? _buildRoomAvatar(avatarWidth)
                          : null,
                    ),
                    if (widget.isSelectionMode)
                      PositionedDirectional(
                        end: 0,
                        bottom: 0,
                        child: AnimatedScale(
                          scale: widget.isSelected ? 1 : 0.94,
                          duration: const Duration(milliseconds: 150),
                          curve: Curves.easeOut,
                          child: Container(
                            width: 21,
                            height: 21,
                            decoration: BoxDecoration(
                              color: widget.isSelected
                                  ? Palette.accent
                                  : Palette.secondary,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Palette.secondary,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              widget.isSelected
                                  ? Icons.check_rounded
                                  : Icons.circle_outlined,
                              size: 15,
                              color: widget.isSelected
                                  ? Colors.white
                                  : Palette.accentText,
                            ),
                          ),
                        ),
                      ),
                    if (chatModel.type == ChatType.private &&
                        chatModel.presenceVisible &&
                        chatModel.isOnline &&
                        !chatModel.blockedMe &&
                        !chatModel.blockedByMe)
                      Positioned(
                        right: -1,
                        bottom: -1,
                        child: Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            color: const Color(0xFF35C759),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Palette.secondary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 14.0, bottom: 8.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              // The title cluster owns the flexible space.
                              // Only identity indicators stay beside the name.
                              Expanded(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      fit: FlexFit.loose,
                                      child: HighlightTextWidget(
                                        key: ValueKey(
                                            "$keyValue${ChatKeys.chatNamePostfix.value}"),
                                        text: chatModel.title,
                                        overFlow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                        normalStyle: const TextStyle(
                                          color: Palette.primaryText,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 16,
                                        ),
                                        highlightStyle: const TextStyle(
                                          color: Palette.primary,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w500,
                                          backgroundColor: Colors.transparent,
                                        ),
                                        highlights: widget.titleHighlights,
                                      ),
                                    ),
                                    if (chatModel.isVerified)
                                      const Padding(
                                        padding: EdgeInsetsDirectional.only(start: 4),
                                        child: Tooltip(
                                          message: 'حساب تأییدشده',
                                          child: Icon(
                                            Icons.verified_rounded,
                                            size: 16,
                                            color: Color(0xFF3390EC),
                                          ),
                                        ),
                                      ),
                                    if (isMuted)
                                      Padding(
                                        padding: const EdgeInsetsDirectional.only(start: 4.0),
                                        child: Icon(
                                          key: ValueKey(
                                              "$keyValue${ChatKeys.chatTileMutePostfix.value}"),
                                          Icons.volume_off,
                                          size: 18,
                                          color: Palette.inactiveSwitch,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Delivery/read state, pin and time retain their
                              // own trailing position and never migrate beside the title.
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  if (sentByUser)
                                    Padding(
                                      padding: const EdgeInsetsDirectional.only(start: 4.0),
                                      child: Icon(
                                        key: ValueKey(
                                            "$keyValue${ChatKeys.chatTileMessageStatusPostfix.value}"),
                                        getMessageStateIcon(displayMessage),
                                        size: 16,
                                        color: Palette.accent,
                                      ),
                                    ),
                                  if (chatModel.isPinned)
                                    const Padding(
                                      padding: EdgeInsetsDirectional.only(start: 4),
                                      child: Tooltip(
                                        message: 'گفتگوی سنجاق‌شده',
                                        child: Icon(
                                          Icons.push_pin_rounded,
                                          size: 13,
                                          color: Palette.accentText,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    key: ValueKey(
                                        "$keyValue${ChatKeys.chatTileDisplayTimePostfix.value}"),
                                    formatTimestamp(displayMessage.timestamp),
                                    style: const TextStyle(
                                      color: Colors.grey,
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(
                            height: 4,
                          ),
                          if (widget.isMessageDisplayed) ...[
                            displayedMessage(
                              keyValue,
                              hasDraft,
                              isGroupChat,
                              senderName,
                              unreadCount,
                              isMentioned,
                              isMuted,
                              displayMessageContentType,
                            ),
                          ]
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showDivider) const Divider(),
        ],
      ),
    );
  }

  int _getUnreadMessageCount() => chatModel.unreadMessagesCount;

  Color _avatarFallbackColor() {
    if (chatModel.type == ChatType.private && !chatModel.isSavedMessages) {
      final currentUserId = ref.read(userProvider)?.id?.trim() ?? '';
      final peerId = chatModel.userIds
          .map((id) => id.trim())
          .firstWhere(
            (id) => id.isNotEmpty && id != currentUserId,
            orElse: () => '',
          );
      if (peerId.isNotEmpty) {
        return ZenoraAvatarAccent.forUserId(peerId);
      }
    }

    if (chatModel.type == ChatType.group ||
        chatModel.type == ChatType.channel) {
      final roomId = chatModel.id?.trim() ?? '';
      if (roomId.isNotEmpty) {
        return ZenoraAvatarAccent.forChat(
          type: chatModel.type.type,
          roomId: roomId,
        );
      }
    }
    return Palette.primary;
  }

  Widget _buildRoomAvatar(double avatarWidth) {
    if (chatModel.isSavedMessages) {
      return SavedMessagesAvatar(size: avatarWidth * 2);
    }
    final photo = chatModel.photo?.trim() ?? '';
    final fallbackColor = _avatarFallbackColor();
    Widget fallback() => AvatarGenerator(
          name: chatModel.title,
          backgroundColor: fallbackColor,
          size: 100,
        );

    if (photo.isEmpty) return fallback();
    // Avatar URLs are protected by the Zenora session cookie. Use the
    // shared authenticated downloader rather than Image.network, which does
    // not inherit Dio's cookie jar.
    return FutureBuilder<Uint8List?>(
      future: ZenoraApiClient.instance.downloadAvatarBytes(photo),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) return fallback();
        return ClipOval(
          child: Image.memory(
            bytes,
            width: avatarWidth * 2,
            height: avatarWidth * 2,
            fit: BoxFit.cover,
          ),
        );
      },
    );
  }

  void filterConfirmationDialog(String action, String chatName,
      {String? chatId}) {
    showConfirmationDialog(
      context: context,
      title: 'Filter chat',
      titleFontWeight: FontWeight.normal,
      titleColor: Palette.primaryText,
      titleFontSize: 18.0,
      subtitle: 'Are you sure you want to $action $chatName?',
      subtitleFontWeight: FontWeight.bold,
      subtitleFontSize: 16.0,
      contentGap: 20.0,
      actionsAlignment: MainAxisAlignment.spaceBetween,
      confirmText: action,
      confirmColor: const Color.fromRGBO(238, 104, 111, 1),
      confirmPadding: const EdgeInsets.only(left: 40.0),
      cancelText: 'Cancel',
      cancelColor: const Color.fromRGBO(100, 181, 239, 1),
      onConfirm: () async {
        if (chatId != null) {
          if (action == 'Filter') {
            await ref
                .read(chattingControllerProvider)
                .filterGroup(chatId: chatId);
          } else {
            await ref
                .read(chattingControllerProvider)
                .unFilterGroup(chatId: chatId);
          }
        }
        if (mounted) {
          context.pop();
        }
      },
      onCancel: () {
        context.pop();
      },
    );
  }
}
,
    caseSensitive: false,
  ).firstMatch(namesText);
  if (othersMatch != null) {
    return '${othersMatch.group(1)}, ${othersMatch.group(2)} and '
        '${othersMatch.group(3)} are typing';
  }
  final names = namesText
      .split(RegExp(r'\\s+(?:and|و|،|,)\\s+', caseSensitive: false))
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .take(2)
      .toList(growable: false);
  if (names.isEmpty) return 'is typing';
  if (names.length == 1) return names.first + ' is typing';
  return names[0] + ' and ' + names[1] + ' are typing';
}

class ChatTileWidget extends ConsumerStatefulWidget {
  const ChatTileWidget({
    super.key,
    required this.chatModel,
    required this.displayMessage,
    required this.sentByUser,
    required this.senderID,
    this.highlights = const [],
    this.titleHighlights = const [],
    this.showDivider = true,
    required this.onChatSelected,
    this.isMessageDisplayed = true,
    this.isForwarding = false,
    this.openMessageId,
    this.onChatSelectedWithMessage,
    this.forceSelectionCallback = false,
    this.senderNameOverride,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onChatLongPressed,
  });

  final ChatModel chatModel;
  final MessageModel displayMessage;
  final String senderID;
  final bool showDivider;
  final bool sentByUser;
  final Function(ChatModel) onChatSelected;
  final bool isMessageDisplayed;
  final bool isForwarding;
  final String? openMessageId;
  final Function(ChatModel, String)? onChatSelectedWithMessage;
  final bool forceSelectionCallback;
  final String? senderNameOverride;
  final bool isSelectionMode;
  final bool isSelected;
  final ValueChanged<ChatModel>? onChatLongPressed;

  final List<MapEntry<int, int>> highlights;
  final List<MapEntry<int, int>> titleHighlights;

  @override
  ConsumerState<ChatTileWidget> createState() => _ChatTileWidget();
}

class _ChatTileWidget extends ConsumerState<ChatTileWidget> {
  // create getter
  late ChatModel chatModel;
  late MessageModel displayMessage;
  late String senderID;
  late bool sentByUser;
  late bool showDivider;
  String _resolvedSenderName = 'Unknown sender';

  @override
  void initState() {
    super.initState();
    chatModel = widget.chatModel;
    displayMessage = widget.displayMessage;
    senderID = widget.senderID;
    sentByUser = widget.sentByUser;
    showDivider = widget.showDivider;
    _resolvedSenderName = _initialSenderName();
    _resolveSenderName();
  }

  @override
  void didUpdateWidget(covariant ChatTileWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatModel != widget.chatModel ||
        oldWidget.displayMessage != widget.displayMessage ||
        oldWidget.senderID != widget.senderID ||
        oldWidget.sentByUser != widget.sentByUser ||
        oldWidget.showDivider != widget.showDivider) {
      chatModel = widget.chatModel;
      displayMessage = widget.displayMessage;
      senderID = widget.senderID;
      sentByUser = widget.sentByUser;
      showDivider = widget.showDivider;
    }

    if (oldWidget.senderID != widget.senderID ||
        oldWidget.senderNameOverride != widget.senderNameOverride) {
      _resolvedSenderName = _initialSenderName();
      _resolveSenderName();
    }
  }

  String? _normalizedName(String? value) {
    final name = value?.trim() ?? '';
    return name.isEmpty || name.toLowerCase() == 'unknown sender'
        ? null
        : name;
  }

  String? _userDisplayName(UserModel? user) {
    if (user == null) return null;
    return _normalizedName(user.screenFirstName) ??
        _normalizedName(user.username);
  }

  String _initialSenderName() {
    final override = _normalizedName(widget.senderNameOverride);
    if (override != null) return override;

    final currentUser = ref.read(userProvider);
    if (currentUser?.id == widget.senderID) {
      return _userDisplayName(currentUser) ?? 'Unknown sender';
    }

    final cachedUser = ref
        .read(chatsViewModelProvider.notifier)
        .getOtherUsers()[widget.senderID];
    return _userDisplayName(cachedUser) ?? 'Unknown sender';
  }

  Future<void> _resolveSenderName() async {
    // A server-provided name is authoritative and avoids an unnecessary
    // profile request. Cached names are also rendered synchronously above.
    if (_normalizedName(widget.senderNameOverride) != null) return;
    final requestedSenderId = widget.senderID.trim();
    if (requestedSenderId.isEmpty) return;

    try {
      final sender = await ref
          .read(chatsViewModelProvider.notifier)
          .getUser(requestedSenderId);
      if (!mounted ||
          widget.senderID != requestedSenderId ||
          _normalizedName(widget.senderNameOverride) != null) {
        return;
      }
      final resolvedName = _userDisplayName(sender);
      if (resolvedName == null || resolvedName == _resolvedSenderName) return;
      setState(() => _resolvedSenderName = resolvedName);
    } catch (_) {
      // Keep the visible fallback row. Sender lookup failures must not hide
      // the message result or turn the complete tile into a skeleton.
    }
  }

  String _getDisplayText(MessageContentType displayMessageContentType) {
    if (chatModel.draft?.isNotEmpty ?? false) {
      return chatModel.draft!;
    }
    if (!displayMessage.isAppropriate) {
      return 'This message has inappropriate content.';
    }

    final content = displayMessage.content;
    switch (displayMessageContentType) {
      case MessageContentType.text:
        return content?.getContent() ?? '';
      case MessageContentType.image:
        if (content is ImageContent &&
            (displayMessage.mediaAttachmentCount > 1 ||
                (content.mediaItems?.length ?? 0) > 1)) {
          final caption = (content.caption ?? '').trim();
          return caption.isEmpty ? 'Album' : 'Album: $caption';
        }
        final photoCaption = content is ImageContent
            ? (content.caption ?? '').trim()
            : '';
        return photoCaption.isEmpty ? 'Photo' : 'Photo: $photoCaption';
      case MessageContentType.video:
        if (content is VideoContent && content.isVideoNote) {
          return 'Video message';
        }
        final videoCaption = content is VideoContent
            ? (content.caption ?? '').trim()
            : '';
        return videoCaption.isEmpty ? 'Video' : 'Video: $videoCaption';
      case MessageContentType.audio:
        if (content is AudioContent && content.isMusic == true) {
          final title = (content.title ?? '').trim();
          final artist = (content.artist ?? '').trim();
          final metadata = <String>[
            if (title.isNotEmpty) title,
            if (artist.isNotEmpty) artist,
          ];
          return metadata.isEmpty ? '🎧 Music' : '🎧 ${metadata.join(' — ')}';
        }
        return 'Voice message';
      case MessageContentType.file:
        final fileName = (content?.getContent() ?? '').trim();
        return fileName.isEmpty ? 'File' : 'File: $fileName';
      case MessageContentType.sticker:
        return 'Sticker';
      case MessageContentType.emoji:
        return 'Emoji';
      case MessageContentType.GIF:
        return 'GIF';
      case MessageContentType.link:
        return content?.getContent() ?? 'Link';
      default:
        return 'Unknown';
    }
  }

  String _previewThumbnailUrl(Map<String, dynamic> item) {
    for (final key in const <String>[
      'chat_list_thumbnail_url',
      'chat_thumbnail_url',
      'thumbnail_url',
    ]) {
      final value = (item[key] ?? '').toString().trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  Widget? _buildMediaPreview() {
    final content = displayMessage.content;
    if (content == null || !displayMessage.isAppropriate) return null;

    if (content is ImageContent) {
      final items = content.mediaItems ?? const <Map<String, dynamic>>[];
      final albumUrls = items
          .map(_previewThumbnailUrl)
          .where((url) => url.isNotEmpty)
          .toList(growable: false);
      final totalCount = displayMessage.mediaAttachmentCount > albumUrls.length
          ? displayMessage.mediaAttachmentCount
          : albumUrls.length;
      if (totalCount > 1 && albumUrls.isNotEmpty) {
        return ChatListMediaPreview(
          imageUrls: albumUrls,
          totalCount: totalCount,
          size: 18,
        );
      }
      final url = (content.thumbnailUrl ?? content.mediaUrl ?? '').trim();
      if (url.isEmpty) return null;
      return ChatListMediaPreview(imageUrls: <String>[url], size: 18);
    }

    if (content is VideoContent) {
      final url = (content.thumbnailUrl ?? content.mediaUrl ?? '').trim();
      if (url.isEmpty) return null;
      return ChatListMediaPreview(
        imageUrls: <String>[url],
        isCircular: content.isVideoNote,
        size: 18,
      );
    }

    if (content is GIFContent || content is StickerContent) {
      final url = (content.mediaUrl ?? '').trim();
      if (url.isEmpty) return null;
      return ChatListMediaPreview(imageUrls: <String>[url], size: 18);
    }

    return null;
  }

  Widget displayedMessage(
    String keyValue,
    bool hasDraft,
    bool isGroupChat,
    String senderName,
    int unreadCount,
    bool isMentioned,
    bool isMuted,
    MessageContentType displayMessageContentType,
  ) {
    final typingText = chatModel.typingText?.trim() ?? '';
    // A local draft remains primary; otherwise live typing temporarily
    // replaces the stale last-message preview, as in Telegram.
    final isTyping = typingText.isNotEmpty && !hasDraft;
    final typingLabel = _typingPreviewLabel(
      typingText,
      isGroupChat: isGroupChat,
    );
    final previewTextColor = isTyping
        ? Theme.of(context).colorScheme.primary
        : hasDraft ||
                displayMessageContentType == MessageContentType.text ||
                widget.highlights.isNotEmpty
            ? Palette.accentText
            : Palette.accent;
    final mediaPreview =
        (hasDraft || isTyping) ? null : _buildMediaPreview();
    final forwardedFromName = !isTyping && displayMessage.isForward
        ? (displayMessage.forwardedFromName?.trim() ?? '')
        : '';
    final forwardLabel = !isTyping && displayMessage.isForward
        ? (forwardedFromName.isEmpty
            ? 'Forwarded message'
            : 'Forwarded from $forwardedFromName')
        : '';

    return Row(
      children: [
        Expanded(
          child: RichText(
            key: ValueKey(
                "$keyValue${ChatKeys.chatTileDisplayTextPostfix.value}"),
            text: TextSpan(
              style: const TextStyle(
                fontSize: 14,
                fontStyle: FontStyle.italic,
              ),
              children: [
                TextSpan(
                  text: isTyping ? '' : hasDraft
                      ? "Draft: "
                      : !isGroupChat || ref.read(userProvider)?.isAdmin == true
                          ? ""
                          : sentByUser
                              ? "You: "
                              : "$senderName: ",
                  style: TextStyle(
                    color: hasDraft
                        ? Palette.banned
                        : isGroupChat
                            ? Palette.primaryText
                            : Palette.accentText,
                    fontWeight: hasDraft ? FontWeight.bold : null,
                  ),
                ),
                if (forwardLabel.isNotEmpty)
                  TextSpan(
                    text: '$forwardLabel: ',
                    style: const TextStyle(
                      color: Palette.accentText,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                if (mediaPreview != null)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: mediaPreview,
                    ),
                  ),
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: HighlightTextWidget(
                    // Keep the readable actor label independent from the dots.
                    text: isTyping ? typingLabel : _getDisplayText(displayMessageContentType),
                    normalStyle: TextStyle(
                      color: previewTextColor,
                      fontWeight: isTyping ? FontWeight.w500 : null,
                      fontStyle: FontStyle.normal,
                    ),
                    highlightStyle: const TextStyle(
                      color: Palette.primary,
                      backgroundColor: Colors.transparent,
                    ),
                    highlights: widget.highlights,
                    overFlow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
                if (isTyping)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 5),
                      child: ChatListTypingIndicator(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (isMentioned || chatModel.unreadMentionsCount > 0 ||
            chatModel.unreadRepliesCount > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.alternate_email_rounded,
                  key: ValueKey(
                    "$keyValue${ChatKeys.chatTileMentionPostfix.value}",
                  ),
                  size: 17,
                  color: Theme.of(context).colorScheme.primary,
                ),
                if (chatModel.unreadMentionsCount +
                        chatModel.unreadRepliesCount >
                    0) ...[
                  const SizedBox(width: 2),
                  Text(
                    (chatModel.unreadMentionsCount +
                                chatModel.unreadRepliesCount >
                            99)
                        ? '99+'
                        : (chatModel.unreadMentionsCount +
                                chatModel.unreadRepliesCount)
                            .toString(),
                    key: ValueKey("$keyValue-chat-tile-mention-reply-count"),
                    style: const TextStyle(
                      fontSize: 11,
                      color: Palette.accentText,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (chatModel.unreadReactionCount > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 7),
            child: Row(
              key: ValueKey("$keyValue-chat-tile-reaction-notification"),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.favorite_rounded,
                  key: ValueKey("$keyValue-chat-tile-reaction-icon"),
                  size: 15,
                  color: previewTextColor,
                ),
                const SizedBox(width: 2),
                Text(
                  chatModel.unreadReactionCount > 99
                      ? '99+'
                      : chatModel.unreadReactionCount.toString(),
                  key: ValueKey("$keyValue-chat-tile-reaction-count"),
                  style: const TextStyle(
                    fontSize: 11,
                    color: Palette.accentText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        if (unreadCount > 0)
          UnreadCountBadge(
            count: unreadCount,
            isMuted: isMuted,
            textKey: ValueKey(
              "$keyValue${ChatKeys.chatTileDisplayUnreadCountPostfix.value}",
            ),
          )
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Build the complete chat/message row immediately. If the sender is not
    // cached yet, _resolveSenderName updates only the sender label when the
    // asynchronous profile request finishes; the result area never skeletons.
    return _buildResolvedTile(_resolvedSenderName);
  }

  Widget _buildResolvedTile(String senderName) {
    final keyValue = (widget.key as ValueKey).value;
    final imageBytes = chatModel.isSavedMessages ? null : chatModel.photoBytes;
    final hasDraft = chatModel.draft?.isNotEmpty ?? false;
    final isGroupChat = chatModel.type == ChatType.group;
    final unreadCount = _getUnreadMessageCount();
    final isMuted = chatModel.isMuted;
    final isMentioned = chatModel.isMentioned;
    final displayMessageContentType = displayMessage.messageContentType;
    const avatarWidth = 28.0;

    if (widget.isForwarding) {
      return _tileBody(
        keyValue,
        avatarWidth,
        imageBytes,
        isMuted,
        hasDraft,
        isGroupChat,
        senderName,
        unreadCount,
        isMentioned,
        displayMessageContentType,
      );
    }

    return InkWell(
      onTap: () {
        if (widget.isSelectionMode) {
          widget.onChatSelected(chatModel);
          return;
        }
        if (widget.forceSelectionCallback) {
          widget.onChatSelected(chatModel);
          return;
        }
        final screenWidth = MediaQuery.of(context).size.width;
        final targetMessageId = widget.openMessageId?.trim();
        if (targetMessageId != null && targetMessageId.isNotEmpty) {
          final onMessageSelected = widget.onChatSelectedWithMessage;
          if (onMessageSelected != null) {
            onMessageSelected(chatModel, targetMessageId);
            return;
          }
          final roomId = chatModel.id?.trim() ?? '';
          final chats = ref.read(chatsViewModelProvider.notifier);
          final cachedChat = roomId.isEmpty ? null : chats.getChatById(roomId);
          final targetChat = cachedChat ?? chatModel;
          if (cachedChat == null && roomId.isNotEmpty) {
            // History requests require the room in the native cache.
            chats.addChat(targetChat);
          }
          final extra = <String, dynamic>{
            'chat': targetChat,
            'message_id': targetMessageId,
          };
          if (screenWidth > 600) {
            context.pushReplacement(Routes.chatScreen, extra: extra);
          } else {
            context.push(Routes.chatScreen, extra: extra);
          }
          return;
        }
        if (screenWidth > 600) {
          widget.onChatSelected(chatModel);
          return;
        }
        context.push(Routes.chatScreen, extra: chatModel);
      },
      onLongPress: widget.isSelectionMode ? null : () {
        if (widget.onChatLongPressed != null) {
          widget.onChatLongPressed!(chatModel);
          return;
        }
        // Keep the legacy admin filter gesture for instances outside the
        // normal chat list.
        if (ref.read(userProvider)?.isAdmin != true) return;
        filterConfirmationDialog(
          chatModel.isFiltered ? 'UnFilter' : 'Filter',
          chatModel.title,
          chatId: chatModel.id,
        );
      },
      child: _tileBody(
        keyValue,
        avatarWidth,
        imageBytes,
        isMuted,
        hasDraft,
        isGroupChat,
        senderName,
        unreadCount,
        isMentioned,
        displayMessageContentType,
      ),
    );
  }

  Widget _tileBody(
      keyValue,
      double avatarWidth,
      Uint8List? imageBytes,
      bool isMuted,
      bool hasDraft,
      bool isGroupChat,
      String senderName,
      int unreadCount,
      bool isMentioned,
      MessageContentType displayMessageContentType) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      color: widget.isSelected
          ? Palette.accent.withOpacity(0.10)
          : Palette.secondary,
      child: Column(
        children: [
          Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(
                    right: 12.0, left: 12.0, top: 8.0, bottom: 8.0),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      key: ValueKey("$keyValue${ChatKeys.chatAvatarPostfix.value}"),
                      radius: avatarWidth,
                      backgroundImage:
                          imageBytes != null ? MemoryImage(imageBytes) : null,
                      backgroundColor: imageBytes == null ? _avatarFallbackColor() : null,
                      child: imageBytes == null
                          ? _buildRoomAvatar(avatarWidth)
                          : null,
                    ),
                    if (widget.isSelectionMode)
                      PositionedDirectional(
                        end: 0,
                        bottom: 0,
                        child: AnimatedScale(
                          scale: widget.isSelected ? 1 : 0.94,
                          duration: const Duration(milliseconds: 150),
                          curve: Curves.easeOut,
                          child: Container(
                            width: 21,
                            height: 21,
                            decoration: BoxDecoration(
                              color: widget.isSelected
                                  ? Palette.accent
                                  : Palette.secondary,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Palette.secondary,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              widget.isSelected
                                  ? Icons.check_rounded
                                  : Icons.circle_outlined,
                              size: 15,
                              color: widget.isSelected
                                  ? Colors.white
                                  : Palette.accentText,
                            ),
                          ),
                        ),
                      ),
                    if (chatModel.type == ChatType.private &&
                        chatModel.presenceVisible &&
                        chatModel.isOnline &&
                        !chatModel.blockedMe &&
                        !chatModel.blockedByMe)
                      Positioned(
                        right: -1,
                        bottom: -1,
                        child: Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            color: const Color(0xFF35C759),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Palette.secondary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 14.0, bottom: 8.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              // The title cluster owns the flexible space.
                              // Only identity indicators stay beside the name.
                              Expanded(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      fit: FlexFit.loose,
                                      child: HighlightTextWidget(
                                        key: ValueKey(
                                            "$keyValue${ChatKeys.chatNamePostfix.value}"),
                                        text: chatModel.title,
                                        overFlow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                        normalStyle: const TextStyle(
                                          color: Palette.primaryText,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 16,
                                        ),
                                        highlightStyle: const TextStyle(
                                          color: Palette.primary,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w500,
                                          backgroundColor: Colors.transparent,
                                        ),
                                        highlights: widget.titleHighlights,
                                      ),
                                    ),
                                    if (chatModel.isVerified)
                                      const Padding(
                                        padding: EdgeInsetsDirectional.only(start: 4),
                                        child: Tooltip(
                                          message: 'حساب تأییدشده',
                                          child: Icon(
                                            Icons.verified_rounded,
                                            size: 16,
                                            color: Color(0xFF3390EC),
                                          ),
                                        ),
                                      ),
                                    if (isMuted)
                                      Padding(
                                        padding: const EdgeInsetsDirectional.only(start: 4.0),
                                        child: Icon(
                                          key: ValueKey(
                                              "$keyValue${ChatKeys.chatTileMutePostfix.value}"),
                                          Icons.volume_off,
                                          size: 18,
                                          color: Palette.inactiveSwitch,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Delivery/read state, pin and time retain their
                              // own trailing position and never migrate beside the title.
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  if (sentByUser)
                                    Padding(
                                      padding: const EdgeInsetsDirectional.only(start: 4.0),
                                      child: Icon(
                                        key: ValueKey(
                                            "$keyValue${ChatKeys.chatTileMessageStatusPostfix.value}"),
                                        getMessageStateIcon(displayMessage),
                                        size: 16,
                                        color: Palette.accent,
                                      ),
                                    ),
                                  if (chatModel.isPinned)
                                    const Padding(
                                      padding: EdgeInsetsDirectional.only(start: 4),
                                      child: Tooltip(
                                        message: 'گفتگوی سنجاق‌شده',
                                        child: Icon(
                                          Icons.push_pin_rounded,
                                          size: 13,
                                          color: Palette.accentText,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    key: ValueKey(
                                        "$keyValue${ChatKeys.chatTileDisplayTimePostfix.value}"),
                                    formatTimestamp(displayMessage.timestamp),
                                    style: const TextStyle(
                                      color: Colors.grey,
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(
                            height: 4,
                          ),
                          if (widget.isMessageDisplayed) ...[
                            displayedMessage(
                              keyValue,
                              hasDraft,
                              isGroupChat,
                              senderName,
                              unreadCount,
                              isMentioned,
                              isMuted,
                              displayMessageContentType,
                            ),
                          ]
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showDivider) const Divider(),
        ],
      ),
    );
  }

  int _getUnreadMessageCount() => chatModel.unreadMessagesCount;

  Color _avatarFallbackColor() {
    if (chatModel.type == ChatType.private && !chatModel.isSavedMessages) {
      final currentUserId = ref.read(userProvider)?.id?.trim() ?? '';
      final peerId = chatModel.userIds
          .map((id) => id.trim())
          .firstWhere(
            (id) => id.isNotEmpty && id != currentUserId,
            orElse: () => '',
          );
      if (peerId.isNotEmpty) {
        return ZenoraAvatarAccent.forUserId(peerId);
      }
    }

    if (chatModel.type == ChatType.group ||
        chatModel.type == ChatType.channel) {
      final roomId = chatModel.id?.trim() ?? '';
      if (roomId.isNotEmpty) {
        return ZenoraAvatarAccent.forChat(
          type: chatModel.type.type,
          roomId: roomId,
        );
      }
    }
    return Palette.primary;
  }

  Widget _buildRoomAvatar(double avatarWidth) {
    if (chatModel.isSavedMessages) {
      return SavedMessagesAvatar(size: avatarWidth * 2);
    }
    final photo = chatModel.photo?.trim() ?? '';
    final fallbackColor = _avatarFallbackColor();
    Widget fallback() => AvatarGenerator(
          name: chatModel.title,
          backgroundColor: fallbackColor,
          size: 100,
        );

    if (photo.isEmpty) return fallback();
    // Avatar URLs are protected by the Zenora session cookie. Use the
    // shared authenticated downloader rather than Image.network, which does
    // not inherit Dio's cookie jar.
    return FutureBuilder<Uint8List?>(
      future: ZenoraApiClient.instance.downloadAvatarBytes(photo),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) return fallback();
        return ClipOval(
          child: Image.memory(
            bytes,
            width: avatarWidth * 2,
            height: avatarWidth * 2,
            fit: BoxFit.cover,
          ),
        );
      },
    );
  }

  void filterConfirmationDialog(String action, String chatName,
      {String? chatId}) {
    showConfirmationDialog(
      context: context,
      title: 'Filter chat',
      titleFontWeight: FontWeight.normal,
      titleColor: Palette.primaryText,
      titleFontSize: 18.0,
      subtitle: 'Are you sure you want to $action $chatName?',
      subtitleFontWeight: FontWeight.bold,
      subtitleFontSize: 16.0,
      contentGap: 20.0,
      actionsAlignment: MainAxisAlignment.spaceBetween,
      confirmText: action,
      confirmColor: const Color.fromRGBO(238, 104, 111, 1),
      confirmPadding: const EdgeInsets.only(left: 40.0),
      cancelText: 'Cancel',
      cancelColor: const Color.fromRGBO(100, 181, 239, 1),
      onConfirm: () async {
        if (chatId != null) {
          if (action == 'Filter') {
            await ref
                .read(chattingControllerProvider)
                .filterGroup(chatId: chatId);
          } else {
            await ref
                .read(chattingControllerProvider)
                .unFilterGroup(chatId: chatId);
          }
        }
        if (mounted) {
          context.pop();
        }
      },
      onCancel: () {
        context.pop();
      },
    );
  }
}
