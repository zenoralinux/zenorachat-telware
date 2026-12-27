// ignore_for_file: must_be_immutable

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_queue_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_video_note_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/message_sender_avatar_widget.dart';
import 'package:telware_cross_platform/features/chat/providers/chat_provider.dart';
import 'package:telware_cross_platform/features/chat/view/widget/date_label_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/message_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/utils/message_selection_state.dart';
import 'package:telware_cross_platform/features/chat/utils/message_direction.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_grouping.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_auto_download_media.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';

class ChatMessagesList extends ConsumerStatefulWidget {
  ChatMessagesList({
    super.key,
    required this.scrollController,
    required this.chatContent,
    required this.selectedMessageKeys,
    required this.selectionRoomId,
    required this.type,
    required this.messageMatches,
    required this.replyMessage,
    required this.chatId,
    required this.pinnedMessages,
    required this.messages,
    required this.updateChatMessages,
    required this.onPin,
    required this.onLongPress,
    required this.onReply,
    required this.onEdit,
    this.showExtention = true,
    this.chat,
    this.alwaysShow=false,
    this.threadRootMessageId,
    this.messageKeys,
    this.highlightedMessageId,
    this.highlightedReactionMessageId,
    this.highlightedReactionEmoji,
    this.reactionPolicy = const ZenoraReactionPolicy(),
    this.onReact,
    this.onReactionDetails,
    this.onBotStart,
    this.onOpenReplyPreview,
    this.highlightedMessageColor,
  });

  final ScrollController scrollController;
  final ChatType type;
  final String? chatId;
  List chatContent;
  List<MessageModel> messages;
  final Set<String> selectedMessageKeys;
  final String selectionRoomId;
  List<MessageModel> pinnedMessages;
  Map<int, List<MapEntry<int, int>>> messageMatches;
  MessageModel? replyMessage;
  final Function(List<MessageModel> messages) updateChatMessages;
  final Function(MessageModel message) onPin;
  final Function(MessageModel message) onLongPress;
  final Function(MessageModel message) onReply;
  final Function(MessageModel message) onEdit;
  final bool showExtention;
  final ChatModel? chat;
  final bool alwaysShow;
  final String? threadRootMessageId;
  final Map<String, GlobalKey>? messageKeys;
  final String? highlightedMessageId;
  final String? highlightedReactionMessageId;
  final String? highlightedReactionEmoji;
  final ZenoraReactionPolicy reactionPolicy;
  final Future<void> Function(MessageModel message, String emoji)? onReact;
  final void Function(MessageModel message)? onReactionDetails;
  final VoidCallback? onBotStart;
  final void Function(String messageId, Color accentColor)? onOpenReplyPreview;
  final Color? highlightedMessageColor;

  @override
  ConsumerState<ConsumerStatefulWidget> createState() =>
      _ChatMessagesListState();
}

class _ChatMessagesListState extends ConsumerState<ChatMessagesList> {
  String _lastAutoDownloadSyncKey = '';

  void _requestAutoDownloadSync(String currentUserId) {
    final roomId = (widget.chat?.id ?? widget.chatId ?? '').trim();
    if (roomId.isEmpty || currentUserId.trim().isEmpty) return;

    final signature = <String>[
      roomId,
      widget.type.type,
      currentUserId,
      ...widget.messages.map((message) =>
          '${message.id ?? message.localId}:${message.messageContentType.name}:${message.content?.toJson()}'),
    ].join('|');
    if (signature == _lastAutoDownloadSyncKey) return;
    _lastAutoDownloadSyncKey = signature;

    final messages = List<MessageModel>.from(widget.messages);
    final chatType = widget.chat?.getChatTypeString() ?? widget.type.type;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ZenoraAutoDownloadCoordinator.initialize().then((_) async {
        final client = ZenoraApiClient.instance;
        for (final message in messages) {
          if (!mounted) return;
          final outgoing = isZenoraMessageOutgoing(
            roomType: widget.type,
            senderId: message.senderId,
            currentUserId: currentUserId,
            isChannelGroupMirror: message.isChannelGroupMirror,
          );
          if (outgoing || message.isAnnouncement ||
              message.messageType == MessageType.announcement) {
            continue;
          }

          final descriptors = buildZenoraAutoDownloadDescriptors(
            message: message,
            roomId: roomId,
            chatType: chatType,
            resolveUrl: client.resolveProtectedMediaDownloadUrl,
          );
          for (final descriptor in descriptors) {
            unawaited(
              ZenoraAutoDownloadCoordinator.schedule(
                url: descriptor.url,
                cacheKey: descriptor.cacheKey,
                fileName: descriptor.fileName,
                mediaType: descriptor.mediaType,
                chatType: chatType,
                sizeBytes: descriptor.sizeBytes,
                existingPath: descriptor.existingPath,
                onDownloaded: (path) {
                  if (!mounted) return;
                  if (descriptor.updateMediaItemPath) {
                    ref.read(chattingControllerProvider)
                        .updateMessageMediaItemFilePath(
                      roomId,
                      descriptor.messageId,
                      descriptor.uploadId,
                      path,
                      mediaItemIndex: descriptor.mediaItemIndex,
                    );
                  } else {
                    onMediaDownloaded(path, descriptor.messageId, roomId);
                  }
                },
              ),
            );
          }
        }
      }));
    });
  }
  @override
  void initState() {
    super.initState();
    _syncMediaQueue();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _requestAutoDownloadSync(ref.read(userProvider)?.id ?? '');
  }

  @override
  void didUpdateWidget(covariant ChatMessagesList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMediaQueue();
    _requestAutoDownloadSync(ref.read(userProvider)?.id ?? '');
  }

  void _syncMediaQueue() {
    ZenoraVoicePlaybackService.ensureInitialized();
    ZenoraVideoNotePlaybackService.ensureInitialized();
    final roomId = (widget.chat?.id ?? widget.chatId ?? '').trim();
    if (roomId.isEmpty) return;
    final queue = <ZenoraMediaQueueItem>[];
    for (final message in widget.messages) {
      final rawId = (message.id ?? '').trim();
      final messageId = rawId.isNotEmpty
          ? rawId
          : message.localId.trim();
      if (messageId.isEmpty) continue;
      final messageKey = '$roomId:$messageId';
      final content = message.content;
      if (message.messageContentType == MessageContentType.audio &&
          content is AudioContent &&
          content.isMusic != true) {
        queue.add(
          ZenoraMediaQueueItem(
            kind: ZenoraMediaQueueKind.voice,
            messageKey: messageKey,
            roomId: roomId,
            messageId: messageId,
            filePath: (content.filePath ?? '').trim(),
            fileName: (content.fileName ?? 'voice.m4a').trim(),
            downloadUrl: (content.downloadUrl ?? content.mediaUrl ?? '').trim(),
            durationSeconds: content.duration ?? 0,
          ),
        );
      } else if (message.messageContentType == MessageContentType.video &&
          content is VideoContent &&
          content.isVideoNote) {
        queue.add(
          ZenoraMediaQueueItem(
            kind: ZenoraMediaQueueKind.videoNote,
            messageKey: messageKey,
            roomId: roomId,
            messageId: messageId,
            filePath: (content.filePath ?? '').trim(),
            fileName: (content.fileName ?? 'video-note.mp4').trim(),
            downloadUrl: (content.downloadUrl ?? content.mediaUrl ?? '').trim(),
            thumbnailUrl: (content.thumbnailUrl ?? '').trim(),
            caption: (content.caption ?? '').trim(),
            durationSeconds: content.duration ?? 0,
          ),
        );
      }
    }
    ZenoraMediaPlaybackQueueService.instance.updateRoomQueue(roomId, queue);
    _requestAutoDownloadSync(ref.read(userProvider)?.id ?? '');
  }

  bool _isSelected(MessageModel message) => widget.selectedMessageKeys
      .contains(messageSelectionKey(widget.selectionRoomId, message));

  @override
  Widget build(BuildContext context) {
    ref.listen(userProvider, (previous, next) {
      final nextUserId = next?.id ?? '';
      if (nextUserId.isNotEmpty) _requestAutoDownloadSync(nextUserId);
    });
    final currentUserId = ref.watch(userProvider)?.id ?? '';
    // Index message relationships once per build. The previous per-row
    // indexWhere()/where() scans approached O(N^2) for long conversations.
    final messageIndexById = <String, int>{};
    final threadsByParent = <String, List<MessageModel>>{};
    for (var messageIndex = 0;
        messageIndex < widget.messages.length;
        messageIndex++) {
      final message = widget.messages[messageIndex];
      final id = message.id;
      if (id != null && id.isNotEmpty) {
        messageIndexById[id] = messageIndex;
      }
      final parentId = message.parentMessage;
      if (parentId != null && parentId.isNotEmpty) {
        (threadsByParent[parentId] ??= <MessageModel>[]).add(message);
      }
    }

    final contentLength = widget.chatContent.length;
    return ListView.builder(
      reverse: true,
      controller: widget.scrollController,
      padding: const EdgeInsets.symmetric(vertical: 10),
      // A focused pin jump asks ChatScreen to reveal a row inside an around_id
      // page. Temporarily building that bounded page keeps the existing
      // GlobalKey/Scrollable.ensureVisible path working with lazy rendering.
      cacheExtent: widget.highlightedMessageId == null ? 900 : 12000,
      itemCount: contentLength + 1,
      itemBuilder: (context, builderIndex) {
        // The original reversed SingleChildScrollView contained a normal
        // Column: its final child (latest message) was at the bottom. Reverse
        // the builder index to preserve that exact ordering.
        if (builderIndex == contentLength) {
          return SizedBox(height: 5.0 * widget.pinnedMessages.length);
        }
        final index = contentLength - 1 - builderIndex;
        final item = widget.chatContent[index];
        if (item is DateLabelWidget || item is InkWell) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: item,
          );
        }
        if (item is! MessageModel) return const SizedBox.shrink();

        final parentId = item.parentMessage;
        final parentIndex = parentId == null || parentId == widget.threadRootMessageId
            ? -1
            : (messageIndexById[parentId] ?? -1);
        final parentMessage =
            parentIndex >= 0 ? widget.messages[parentIndex] : null;
        final thread = item.id == null
            ? const <MessageModel>[]
            : (threadsByParent[item.id!] ?? const <MessageModel>[]);

        final currentUserId = ref.read(userProvider)?.id ?? '';
        final isSystemMessage = item.isAnnouncement ||
            item.messageType == MessageType.announcement;
        final groupPosition = ZenoraMessageGroupResolver.resolve(
          items: widget.chatContent,
          index: index,
          roomType: widget.type,
        );
        final isGroupStart =
            groupPosition == ZenoraMessageGroupPosition.single ||
                groupPosition == ZenoraMessageGroupPosition.first;
        final isGroupEnd =
            groupPosition == ZenoraMessageGroupPosition.single ||
                groupPosition == ZenoraMessageGroupPosition.last;
        final isOutgoingMessage = isZenoraMessageOutgoing(
          roomType: widget.type,
          senderId: item.senderId,
          currentUserId: currentUserId,
          isChannelGroupMirror: item.isChannelGroupMirror,
        );
        final isIncomingRoomMessage = shouldShowMessageSenderAvatar(
          roomType: widget.type,
          isSystemMessage: isSystemMessage,
          currentUserId: currentUserId,
          isOutgoingMessage: isOutgoingMessage,
        );
        final tileMessage = widget.type == ChatType.channel && !isSystemMessage
            ? item.copyWith(
                // Preserve the real author ID for owner edit/delete permissions;
                // only the visual sender identity is the channel itself.
                searchSenderDisplayName: widget.chat?.title ?? 'Channel',
                searchSenderAvatarUrl: widget.chat?.photo ?? '',
                searchSenderType: 'channel',
                searchSenderRoomId: widget.chat?.id ?? '',
              )
            : item;

        final senderId = tileMessage.senderId.trim();
        final roomId = (widget.chat?.id ?? widget.chatId ?? '').trim();
        final senderIdentityKey =
            ZenoraAvatarAccent.identityKeyForMessageSender(
          roomType: widget.type.type,
          roomId: roomId,
          senderId: senderId,
          senderType: tileMessage.searchSenderType,
          senderRoomId: tileMessage.searchSenderRoomId,
          isChannelGroupMirror: tileMessage.isChannelGroupMirror,
        );
        final senderNameColor = senderIdentityKey == null
            ? Palette.primary
            : ZenoraAvatarAccent.forIdentityKey(senderIdentityKey);
        final senderAvatarIdentity = senderIdentityKey;

        final messageTile = MessageTileWidget(
          key: ValueKey(
            '${MessageKeys.messagePrefix}${item.localId.isNotEmpty ? item.localId : (item.id ?? index.toString())}',
          ),
          messageModel: tileMessage,
          chatId: roomId,
          isSentByMe: isOutgoingMessage,
          isCurrentUserAuthor: item.senderId == currentUserId,
          showInfo: widget.type != ChatType.private &&
              (widget.type != ChatType.group || isGroupStart),
          groupPosition: groupPosition,
          bubbleRepaint: widget.scrollController,
          onOpenReplyPreview: widget.onOpenReplyPreview,
          nameColor: senderNameColor,
          highlights: widget.messageMatches[index] ?? const [MapEntry(0, 0)],
          onDownloadTap: (String? filePath) {
            onMediaDownloaded(
              filePath,
              item.id ?? item.localId,
              widget.chatId,
            );
          },
          onMediaItemDownloaded: (uploadId, filePath) {
            ref.read(chattingControllerProvider).updateMessageMediaItemFilePath(
                  widget.chatId ?? '',
                  item.id ?? item.localId,
                  uploadId,
                  filePath,
                );
          },
          onReply: widget.onReply,
          onEdit: widget.onEdit,
          onPin: widget.onPin,
          onPress: null,
          onLongPress: widget.onLongPress,
          selectionGestureManagedByParent: true,
          enableSwipeReply: widget.selectedMessageKeys.isEmpty,
          parentMessage: parentMessage,
          thread: thread,
          showExtention: widget.showExtention,
          chat: widget.chat,
          highlightedReactionEmoji:
              widget.highlightedReactionMessageId == item.id
                  ? widget.highlightedReactionEmoji
                  : null,
          reactionPolicy: widget.reactionPolicy,
          onReact: widget.onReact == null
              ? null
              : (emoji) => widget.onReact!(item, emoji),
          onReactionDetails: widget.onReactionDetails == null
              ? null
              : () => widget.onReactionDetails!(item),
          onBotStart: widget.onBotStart,
        );

        final messageId = item.id;
        final targetKey = messageId == null || messageId.isEmpty
            ? null
            : widget.messageKeys?.putIfAbsent(messageId, () => GlobalKey());
        final isHighlighted =
            messageId != null && messageId == widget.highlightedMessageId;
        Widget displayTile = isHighlighted
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: (widget.highlightedMessageColor ?? Colors.amber)
                      .withOpacity(0.18),
                  border: Border.all(
                    color: (widget.highlightedMessageColor ?? Colors.amber)
                        .withOpacity(0.72),
                    width: 1,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: messageTile,
                ),
              )
            : messageTile;
        if (targetKey != null) {
          displayTile = KeyedSubtree(
            key: targetKey,
            child: displayTile,
          );
        }

        if (isSystemMessage) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4.0),
            child: Center(child: displayTile),
          );
        }

        final selected = _isSelected(item);
        final selectionMode = widget.selectedMessageKeys.isNotEmpty;
        final isGroupedMessage =
            groupPosition != ZenoraMessageGroupPosition.single;
        return (item.parentMessage == null ||
                widget.chat?.type != ChatType.channel ||
                widget.alwaysShow == true ||
                (widget.highlightedMessageId != null &&
                    item.id == widget.highlightedMessageId))
            ? GestureDetector(
                key: ValueKey<String>(
                  'message-selection-row:${messageSelectionKey(widget.selectionRoomId, item)}',
                ),
                behavior: HitTestBehavior.opaque,
                onTap: selectionMode ? () => widget.onLongPress(item) : null,
                onLongPress: () => widget.onLongPress(item),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(
                    vertical: isGroupedMessage ? 1 : 2,
                    horizontal: 0,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0x1F3390EC)
                        : Colors.transparent,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                      if (selectionMode)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            width: 23,
                            height: 23,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: selected
                                  ? const Color(0xFF3390EC)
                                  : Colors.transparent,
                              border: Border.all(
                                color: selected
                                    ? const Color(0xFF3390EC)
                                    : Theme.of(context).colorScheme.onSurface.withOpacity(0.55),
                                width: 1.7,
                              ),
                            ),
                            child: selected
                                ? const Icon(Icons.check, color: Colors.white, size: 16)
                                : null,
                          ),
                        ),
                      if (isIncomingRoomMessage)
                        AbsorbPointer(
                          absorbing: selectionMode,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(end: 7),
                            child: SizedBox(
                              width: 34,
                              child: isGroupEnd
                                  ? MessageSenderAvatarWidget(
                                      key: ValueKey(
                                        'sender-avatar-${senderAvatarIdentity ?? senderId}',
                                      ),
                                      userId: tileMessage.senderId,
                                      senderDisplayName:
                                          tileMessage.searchSenderDisplayName,
                                      avatarUrl: tileMessage.searchSenderAvatarUrl,
                                      avatarIdentity: senderAvatarIdentity,
                                      size: 34,
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      Expanded(
                        child: Align(
                          alignment: isOutgoingMessage
                              ? AlignmentDirectional.centerEnd
                              : AlignmentDirectional.centerStart,
                          child: AbsorbPointer(
                            absorbing: selectionMode,
                            child: displayTile,
                          ),
                        ),
                      ),
                      ],
                    ),
                  ),
                ),
              )
            : const SizedBox();
      },
    );
  }


  //----------------------------------------------------------------------------
  //-------------------------------Media----------------------------------------

  void onMediaDownloaded(String? filePath, String messageId, String? chatId) {
    if (filePath == null) {
      showToastMessage('File has been deleted ask the sender to resend it');
      return;
    }

    if (chatId == null) {
      showToastMessage('Chat ID is missing');
      return;
    }
    debugPrint("Downloaded file path: $filePath");

    debugPrint("Message ID: $messageId");
    debugPrint("Chat ID: $chatId");
    ref
        .read(chattingControllerProvider)
        .editMessageFilePath(chatId, messageId, filePath);
    if (!mounted) return;
    List<MessageModel> messages =
        ref.read(chatProvider(chatId))?.messages ?? [];
    widget.updateChatMessages(messages);
  }
}
