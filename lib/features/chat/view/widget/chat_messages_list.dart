// ignore_for_file: must_be_immutable

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_auto_download_scanner.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_queue_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_video_note_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/message_sender_avatar_widget.dart';
import 'package:telware_cross_platform/features/chat/providers/chat_provider.dart';
import 'package:telware_cross_platform/features/chat/view/widget/date_label_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/message_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_swipe_to_reply.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/utils/message_selection_state.dart';
import 'package:telware_cross_platform/features/chat/utils/message_direction.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_grouping.dart';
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
    this.highlightedUploadId,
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
  final int? highlightedUploadId;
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
  static const double _autoDownloadVisibilityThreshold = 0.5;
  static const Duration _autoDownloadVisibilityDwell = Duration(milliseconds: 300);
  final Map<String, double> _autoDownloadVisibilityFractions = <String, double>{};
  final Map<String, Timer> _autoDownloadVisibilityTimers = <String, Timer>{};
  final Set<String> _visibleAutoDownloadMessageIds = <String>{};
  Timer? _autoDownloadScanDebounce;
  String _visibilityRoomId = '';

  List<MessageModel>? _indexedMessages;
  int _indexedMessageCount = 0;
  final Map<String, int> _messageIndexById = <String, int>{};
  final Map<String, List<MessageModel>> _threadsByParent =
      <String, List<MessageModel>>{};

  List<MessageModel>? _mediaQueueMessages;
  int _mediaQueueMessageCount = 0;
  String _mediaQueueRoomId = '';
  final List<ZenoraMediaQueueItem> _mediaQueueItems =
      <ZenoraMediaQueueItem>[];

  @override
  void initState() {
    super.initState();
    _visibilityRoomId = (widget.chat?.id ?? widget.chatId ?? '').trim();
    VisibilityDetectorController.instance.updateInterval = const Duration(milliseconds: 100);
    ref.listenManual(userProvider, (previous, next) {
      if (previous?.id != next?.id) {
        if (mounted) setState(() {});
        _scheduleVisibleAutoDownloadScan();
      }
    });
    _syncMediaQueue();
    _scanAutoDownloads();
  }

  @override
  void didUpdateWidget(covariant ChatMessagesList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextRoomId = (widget.chat?.id ?? widget.chatId ?? '').trim();
    if (nextRoomId != _visibilityRoomId) {
      _clearAutoDownloadVisibilityState();
      _visibilityRoomId = nextRoomId;
    }
    _pruneAutoDownloadVisibilityState();
    _syncMediaQueue();
    _scheduleVisibleAutoDownloadScan();
  }

  String _autoDownloadMessageId(MessageModel message) {
    final id = (message.id ?? '').trim();
    return id.isNotEmpty ? id : message.localId.trim();
  }

  bool _supportsAutoDownload(MessageModel message) {
    final content = message.content;
    return content is ImageContent || content is VideoContent ||
        content is AudioContent || content is DocumentContent || content is GIFContent;
  }

  void _clearAutoDownloadVisibilityState() {
    for (final timer in _autoDownloadVisibilityTimers.values) {
      timer.cancel();
    }
    _autoDownloadVisibilityTimers.clear();
    _autoDownloadVisibilityFractions.clear();
    _visibleAutoDownloadMessageIds.clear();
  }

  void _pruneAutoDownloadVisibilityState() {
    final ids = widget.messages.map(_autoDownloadMessageId).where((id) => id.isNotEmpty).toSet();
    final removed = _autoDownloadVisibilityFractions.keys.where((id) => !ids.contains(id)).toList();
    for (final id in removed) {
      _autoDownloadVisibilityTimers.remove(id)?.cancel();
      _autoDownloadVisibilityFractions.remove(id);
      _visibleAutoDownloadMessageIds.remove(id);
    }
  }

  void _onAutoDownloadVisibilityChanged(String messageId, double fraction) {
    if (!mounted || messageId.isEmpty) return;
    _autoDownloadVisibilityFractions[messageId] = fraction;
    if (fraction >= _autoDownloadVisibilityThreshold) {
      if (_visibleAutoDownloadMessageIds.contains(messageId) ||
          _autoDownloadVisibilityTimers.containsKey(messageId)) return;
      _autoDownloadVisibilityTimers[messageId] = Timer(_autoDownloadVisibilityDwell, () {
        _autoDownloadVisibilityTimers.remove(messageId);
        if (!mounted || (_autoDownloadVisibilityFractions[messageId] ?? 0) < _autoDownloadVisibilityThreshold) return;
        if (_visibleAutoDownloadMessageIds.add(messageId)) {
          setState(() {});
          _scheduleVisibleAutoDownloadScan();
        }
      });
      return;
    }
    _autoDownloadVisibilityTimers.remove(messageId)?.cancel();
    if (_visibleAutoDownloadMessageIds.remove(messageId)) {
      setState(() {});
      _scheduleVisibleAutoDownloadScan();
    }
  }

  Widget _trackAutoDownloadVisibility(MessageModel message, Widget child) {
    if (!_supportsAutoDownload(message)) return child;
    final roomId = (widget.chat?.id ?? widget.chatId ?? '').trim();
    final messageId = _autoDownloadMessageId(message);
    if (roomId.isEmpty || messageId.isEmpty) return child;
    return VisibilityDetector(
      key: Key('zenora-auto-download:$roomId:$messageId'),
      onVisibilityChanged: (info) => _onAutoDownloadVisibilityChanged(messageId, info.visibleFraction),
      child: child,
    );
  }

  void _scheduleVisibleAutoDownloadScan() {
    _autoDownloadScanDebounce?.cancel();
    _autoDownloadScanDebounce = Timer(const Duration(milliseconds: 60), () {
      if (mounted) _scanAutoDownloads();
    });
  }

  void _scanAutoDownloads() {
    final roomId = (widget.chat?.id ?? widget.chatId ?? '').trim();
    if (roomId.isEmpty || widget.messages.isEmpty) return;
    final currentUserId = (ref.read(userProvider)?.id ?? '').trim();
    final isSavedMessages = widget.chat?.isSavedMessages == true;
    if (currentUserId.isEmpty &&
        !isSavedMessages &&
        widget.type != ChatType.channel) {
      return;
    }
    final visibleMessages = widget.messages.where((message) =>
        _visibleAutoDownloadMessageIds.contains(_autoDownloadMessageId(message))).toList(growable: false);
    if (visibleMessages.isEmpty) return;
    unawaited(ZenoraAutoDownloadScanner.instance.scan(
      roomId: roomId,
      roomType: widget.type,
      currentUserId: currentUserId,
      isSavedMessages: isSavedMessages,
      messages: List<MessageModel>.unmodifiable(visibleMessages),
      isMessageVisible: (messageId) =>
          mounted &&
          _visibilityRoomId == roomId &&
          _visibleAutoDownloadMessageIds.contains(messageId),
      onDownloaded: (candidate, filePath) {
        if (!mounted) return;
        final controller = ref.read(chattingControllerProvider);
        if (candidate.updateMediaItemPath && candidate.uploadId > 0) {
          controller.updateMessageMediaItemFilePath(
            candidate.roomId,
            candidate.messageId,
            candidate.uploadId,
            filePath,
          );
        } else {
          controller.editMessageFilePath(
            candidate.roomId,
            candidate.messageId,
            filePath,
          );
        }
      },
    ));
  }

  @override
  void dispose() {
    _autoDownloadScanDebounce?.cancel();
    _clearAutoDownloadVisibilityState();
    super.dispose();
  }

  bool _hasIdenticalMessagePrefix(
    List<MessageModel> previous,
    List<MessageModel> next,
    int prefixLength,
  ) {
    if (next.length < prefixLength || previous.length < prefixLength) {
      return false;
    }
    for (var index = 0; index < prefixLength; index++) {
      if (!identical(previous[index], next[index])) return false;
    }
    return true;
  }

  void _appendMediaQueueMessage(MessageModel message, String roomId) {
    final rawId = (message.id ?? '').trim();
    final messageId = rawId.isNotEmpty ? rawId : message.localId.trim();
    if (messageId.isEmpty) return;

    final messageKey = '$roomId:$messageId';
    final content = message.content;
    if (message.messageContentType == MessageContentType.audio &&
        content is AudioContent &&
        content.isMusic != true) {
      _mediaQueueItems.add(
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
      _mediaQueueItems.add(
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

  void _syncMediaQueue() {
    ZenoraVoicePlaybackService.ensureInitialized();
    ZenoraVideoNotePlaybackService.ensureInitialized();
    final roomId = (widget.chat?.id ?? widget.chatId ?? '').trim();
    if (roomId.isEmpty) return;

    final messages = widget.messages;
    if (roomId == _mediaQueueRoomId &&
        identical(_mediaQueueMessages, messages) &&
        _mediaQueueMessageCount == messages.length) {
      return;
    }

    final previousMessages = _mediaQueueMessages;
    final canAppend = roomId == _mediaQueueRoomId &&
        previousMessages != null &&
        messages.length >= _mediaQueueMessageCount &&
        _hasIdenticalMessagePrefix(
          previousMessages,
          messages,
          _mediaQueueMessageCount,
        );

    if (!canAppend) _mediaQueueItems.clear();
    final firstUnindexed = canAppend ? _mediaQueueMessageCount : 0;
    for (var index = firstUnindexed; index < messages.length; index++) {
      _appendMediaQueueMessage(messages[index], roomId);
    }

    _mediaQueueRoomId = roomId;
    _mediaQueueMessages = messages;
    _mediaQueueMessageCount = messages.length;
    ZenoraMediaPlaybackQueueService.instance.updateRoomQueue(
      roomId,
      List<ZenoraMediaQueueItem>.unmodifiable(_mediaQueueItems),
    );
  }

  void _indexMessageRange(List<MessageModel> messages, int startIndex) {
    for (var index = startIndex; index < messages.length; index++) {
      final message = messages[index];
      final id = message.id;
      if (id != null && id.isNotEmpty) _messageIndexById[id] = index;
      final parentId = message.parentMessage;
      if (parentId != null && parentId.isNotEmpty) {
        (_threadsByParent[parentId] ??= <MessageModel>[]).add(message);
      }
    }
  }

  void _ensureMessageRelationshipIndexes() {
    final messages = widget.messages;
    final previousMessages = _indexedMessages;
    final previousCount = _indexedMessageCount;
    if (previousMessages != null &&
        identical(previousMessages, messages) &&
        previousCount == messages.length) {
      return;
    }

    final canAppend = previousMessages != null &&
        messages.length >= previousCount &&
        _hasIdenticalMessagePrefix(
          previousMessages,
          messages,
          previousCount,
        );

    if (!canAppend) {
      _messageIndexById.clear();
      _threadsByParent.clear();
      _indexMessageRange(messages, 0);
    } else {
      _indexMessageRange(messages, previousCount);
    }

    _indexedMessages = messages;
    _indexedMessageCount = messages.length;
  }

  bool _isSelected(MessageModel message) => widget.selectedMessageKeys
      .contains(messageSelectionKey(widget.selectionRoomId, message));

  @override
  Widget build(BuildContext context) {
    // Relationship maps are retained across local visibility/selection builds.
    // Appended history adds only its new suffix; prepend/reorder replaces maps.
    _ensureMessageRelationshipIndexes();
    final messageIndexById = _messageIndexById;
    final threadsByParent = _threadsByParent;
    final contentLength = widget.chatContent.length;
    return ListView.builder(
      reverse: true,
      controller: widget.scrollController,
      padding: const EdgeInsets.symmetric(vertical: 10),
      // Keep a bounded prefetch window during normal reading and programmatic
      // jumps. A highlight must never force thousands of media rows into cache.
      cacheExtent: 900,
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
        final channelAccentIdentity =
            roomId.isEmpty ? '' : 'channel:$roomId';
        final hasUserIdentity = senderId.isNotEmpty && senderId != '0';
        final senderNameColor = widget.type == ChatType.channel &&
                channelAccentIdentity.isNotEmpty
            ? ZenoraAvatarAccent.forIdentityKey(channelAccentIdentity)
            : widget.type == ChatType.group && hasUserIdentity
                ? ZenoraAvatarAccent.forUserId(senderId)
                : Palette.primary;
        final senderAvatarIdentity = widget.type == ChatType.channel
            ? (channelAccentIdentity.isEmpty ? null : channelAccentIdentity)
            : widget.type == ChatType.group && hasUserIdentity
                ? senderId
                : null;

        final messageTile = MessageTileWidget(
          key: ValueKey(
            '${MessageKeys.messagePrefix}${item.localId.isNotEmpty ? item.localId : (item.id ?? index.toString())}',
          ),
          messageModel: tileMessage,
          chatId: roomId,
          highlightedUploadId: widget.highlightedUploadId,
          autoDownloadEligible:
              _visibleAutoDownloadMessageIds.contains(_autoDownloadMessageId(item)) &&
                  (widget.chat?.isSavedMessages == true ||
                      ((widget.type == ChatType.channel || currentUserId.isNotEmpty) &&
                          !isOutgoingMessage)),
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
          selectionGestureManagedByParent: false,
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
            child: Center(child: _trackAutoDownloadVisibility(item, displayTile)),
          );
        }

        final selected = _isSelected(item);
        final selectionMode = widget.selectedMessageKeys.isNotEmpty;
        final isGroupedMessage =
            groupPosition != ZenoraMessageGroupPosition.single;
        final messageRow = (item.parentMessage == null ||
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
                onLongPress: selectionMode ? () => widget.onLongPress(item) : null,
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
        final rowWithReplyGesture = selectionMode
            ? messageRow
            : ZenoraSwipeToReplyRegion(
                enabled: !selectionMode,
                onReply: () => widget.onReply(item),
                child: messageRow,
              );
        return _trackAutoDownloadVisibility(item, rowWithReplyGesture);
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
    List<MessageModel> messages =
        ref.watch(chatProvider(chatId))?.messages ?? [];
    widget.updateChatMessages(messages);
  }
}
