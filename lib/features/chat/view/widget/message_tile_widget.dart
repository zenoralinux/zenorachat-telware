import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/highlight_text_widget.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_music_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_voice_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/delete_popup_menu.dart';
import 'package:telware_cross_platform/features/chat/view/widget/document_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/image_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_photo_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_video_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/parent_message.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sender_name_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_player_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_player_widget.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';


import '../../../../core/models/chat_model.dart';
import '../screens/create_chat_screen.dart';
import 'announcement_message_extention.dart';

import 'floating_menu_overlay.dart';

class MessageTileWidget extends ConsumerWidget {
  final MessageModel messageModel;
  final String chatId;
  final bool isSentByMe;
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

  const MessageTileWidget(
      {super.key,
      required this.messageModel,
      required this.chatId,
      required this.isSentByMe,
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
      this.showExtention=true});

  // Function to format timestamp to "hh:mm AM/PM"
  String formatTimestamp(DateTime timestamp) {
    final DateFormat formatter = DateFormat('hh:mm a');
    return formatter.format(timestamp);
  }

  Widget textMessage(keyValue, ref, String text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SenderNameWidget(
          keyValue,
          nameColor,
          showInfo: showInfo,
          isSentByMe: isSentByMe,
          userId: messageModel.senderId,
        ),
        if (parentMessage != null) ParentMessage(parentMessage: parentMessage),
        Wrap(
          children: [
            Wrap(
              children: [
                HighlightTextWidget(
                  key: ValueKey(
                      '$keyValue${MessageKeys.messageContentPostfix.value}'),
                  text: text,
                  normalStyle: const TextStyle(
                    color: Palette.primaryText,
                    fontSize: 16,
                  ),
                  highlightStyle: const TextStyle(
                      color: Palette.primaryText,
                      fontSize: 16,
                      backgroundColor: Color.fromRGBO(246, 225, 2, 0.43)),
                  highlights: highlights,
                ),
                SizedBox(width: isSentByMe ? 70.0 : 55.0),
                const Text("")
              ],
            )
          ],
        ),
        (messageModel.parentMessage==null && chat?.type == ChatType.channel)?AnnouncementExtenstion(
          isSentByMe: isSentByMe,
          message: messageModel,
          thread: thread,
          chatId: chatId,
          chatModel: chat,
        ):SizedBox(),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String text = (messageModel.content?.toJson()['text'] ?? '').toString();
    final isSystemMessage = messageModel.isAnnouncement ||
        messageModel.messageType == MessageType.announcement;
    if (isSystemMessage) {
      final body = text.trim();
      if (body.isEmpty) return const SizedBox.shrink();
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Palette.secondary.withOpacity(0.72),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Palette.primaryText,
                  fontSize: 13,
                  height: 1.3,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final keyValue = (key as ValueKey).value;
    bool isPinned = messageModel.isPinned;
    bool isEdited = messageModel.isEdited;
    bool isForwarded = messageModel.isForward;
    if (text.length <= 35 && isPinned) text += '   ';
    if (text.length <= 35 && isEdited) text += '        ';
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
            messageModel.messageContentType == MessageContentType.GIF ||
            messageModel.messageContentType == MessageContentType.emoji ||
            isVideoNote;
    bool mediaMessage =
        messageModel.messageContentType == MessageContentType.audio ||
            messageModel.messageContentType == MessageContentType.image ||
            messageModel.messageContentType == MessageContentType.video;

    return Align(
      alignment: messageAlignment,
      child: GestureDetector(
        onLongPress: () {
          onLongPress(messageModel);
        },
        onTap: onTapOverride ?? (onPress == null
            ? () {
                SystemChannels.textInput.invokeMethod('TextInput.hide');
                late OverlayEntry overlayEntry;
                overlayEntry = OverlayEntry(
                  builder: (context) => FloatingMenuOverlay(
                    isSentByMe:
                        messageModel.senderId == ref.read(userProvider)!.id,
                    onDismiss: () {
                      overlayEntry.remove();
                    },
                    onReply: () {
                      overlayEntry.remove();
                      onReply(messageModel);
                    },
                    onCopy: () {
                      overlayEntry.remove();
                    },
                    onForward: () {
                      overlayEntry.remove();
                      List<MessageModel> messageList = [messageModel];
                      context.push(Routes.createChatScreen, extra: messageList);
                    },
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
                      final msgId = messageModel.id ?? messageModel.localId;
                      showDeleteMessageAlert(
                        context: context,
                        msgId: msgId,
                        chatId: chatId,
                        isUsingMsgLocalId: msgId == messageModel.localId,
                      );
                    },
                    pinned: messageModel.isPinned,
                  ),
                );
                Overlay.of(context).insert(overlayEntry);
              }
            : () {
                onLongPress(messageModel);
              }),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: isVideoNote
              ? EdgeInsets.zero
              : EdgeInsets.symmetric(
                  horizontal: mediaMessage ? 3 : 12,
                  vertical: mediaMessage ? 3 : 7),
          constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75),
          decoration: BoxDecoration(
            gradient: isSentByMe && !noBackGround
                ? LinearGradient(
                    colors: [
                      Color.lerp(Colors.deepPurpleAccent, Colors.white, 0.2) ??
                          Colors.black,
                      Colors.deepPurpleAccent,
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  )
                : null,
            color: isSentByMe || noBackGround ? null : Palette.secondary,
            borderRadius: isVideoNote ? BorderRadius.zero : BorderRadius.circular(20),
          ),
          child: Stack(
            children: [
              if (isForwarded)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Builder(
                    builder: (context) {
                      final isChannelSource =
                          messageModel.forwardedFromType == 'channel' ||
                          messageModel.forwardedFromSourceRoomType == 'channel';
                      final displayName =
                          (messageModel.forwardedFromDisplayName ?? '').trim();
                      final roomName =
                          (messageModel.forwardedFromSourceRoomName ?? '').trim();
                      final username =
                          (messageModel.forwardedFromUsername ?? '').trim();
                      final sourceName = isChannelSource
                          ? (roomName.isNotEmpty
                              ? roomName
                              : (displayName.isNotEmpty ? displayName : username))
                          : (displayName.isNotEmpty
                              ? displayName
                              : (username.isNotEmpty ? username : roomName));
                      final avatarPath =
                          (messageModel.forwardedFromAvatarPath ?? '').trim();

                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            FontAwesomeIcons.share,
                            size: 12,
                            color: Palette.icons,
                          ),
                          const SizedBox(width: 5),
                          if (avatarPath.isNotEmpty && !isChannelSource)
                            FutureBuilder<Uint8List?>(
                              future: ZenoraApiClient.instance
                                  .downloadAvatarBytes(avatarPath),
                              builder: (context, snapshot) {
                                final bytes = snapshot.data;
                                return CircleAvatar(
                                  radius: 9,
                                  backgroundColor:
                                      Palette.icons.withOpacity(0.18),
                                  backgroundImage:
                                      bytes == null ? null : MemoryImage(bytes),
                                  child: bytes == null
                                      ? const Icon(
                                          Icons.person,
                                          size: 12,
                                          color: Palette.icons,
                                        )
                                      : null,
                                );
                              },
                            ),
                          if (avatarPath.isNotEmpty && !isChannelSource)
                            const SizedBox(width: 5),
                          Text(
                            sourceName.isEmpty ? 'Forwarded' : 'Forwarded from',
                            style: const TextStyle(
                              fontStyle: FontStyle.italic,
                              color: Palette.icons,
                              fontSize: 11,
                            ),
                          ),
                          if (sourceName.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                sourceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: Palette.primary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                          if (messageModel.forwardedFromIsVerified) ...[
                            const SizedBox(width: 3),
                            const Icon(
                              Icons.verified,
                              size: 12,
                              color: Palette.accent,
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              Padding(
                padding: EdgeInsets.only(top: isForwarded ? 25 : 0),
                child: _createMessageTile(
                  context,
                  messageModel.messageContentType,
                  keyValue,
                  ref,
                  messageModel.isAppropriate
                      ? text
                      : 'This message has inappropriate content.',
                ),
              ),
              // The timestamp is always in the bottom-right corner if there's space
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.only(top: 5),
                  // Add some space above the timestamp
                  child: Row(
                    children: [
                      if (isPinned) ...[
                        Transform.rotate(
                          angle: 45 *
                              (3.141592653589793 /
                                  180), // Convert degrees to radians
                          child: const Icon(Icons.push_pin_rounded, size: 12),
                        ),
                        const SizedBox(
                          width: 2,
                        )
                      ],
                      if (isEdited) ...[
                        const Text("edited",
                            style: TextStyle(
                              fontSize: 11,
                              color: Palette.primaryText,
                            )),
                        const SizedBox(
                          width: 2,
                        )
                      ],
                      Text(
                        key: ValueKey(
                            '$keyValue${MessageKeys.messageTimePostfix.value}'),
                        formatTimestamp(messageModel.timestamp),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Palette.primaryText,
                        ),
                      ),
                      if (isSentByMe) ...[
                        const SizedBox(width: 4),
                        Icon(
                            key: ValueKey(
                                '$keyValue${MessageKeys.messageStatusPostfix.value}'),
                            messageState,
                            size: 12,
                            color: Palette.primaryText),
                      ]
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _createMessageTile(
      BuildContext context, MessageContentType contentType, keyValue, ref, String text) {
    switch (contentType) {
      case MessageContentType.text || MessageContentType.link:
        return textMessage(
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
            onForward: () {
              context.push(Routes.createChatScreen, extra: <MessageModel>[messageModel]);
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
          return VideoNotePlayerWidget(
            filePath: content.filePath,
            fileName: content.fileName,
            downloadUrl: content.downloadUrl,
            thumbnailUrl: content.thumbnailUrl,
            duration: content.duration,
            caption: content.caption,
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
            onForward: () {
              context.push(Routes.createChatScreen, extra: <MessageModel>[messageModel]);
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
            title: audioContent.title ?? '',
            artist: audioContent.artist ?? '',
            album: audioContent.album ?? '',
            artworkUrl: audioContent.artworkUrl ?? '',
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
            onDownloadTap: onDownloadTap,
          );
        }
        return ZenoraVoiceMessageWidget(
          roomId: chatId,
          messageId: messageModel.id ?? messageModel.localId ?? 'unknown',
          duration: audioContent is AudioContent ? audioContent.duration : null,
          filePath: audioContent?.toJson()["filePath"],
          fileName: audioContent?.toJson()["fileName"],
          url: audioContent is AudioContent ? audioContent.downloadUrl : null,
          onDownloadTap: onDownloadTap,
        );
      case MessageContentType.file:
        return DocumentMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: messageModel.content?.toJson()["filePath"],
          url: messageModel.content?.toJson()["fileUrl"],
          fileName: messageModel.content?.toJson()["fileName"],
          openOptions: () {},
        );
      case MessageContentType.sticker:
        return StickerMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: messageModel.content?.toJson()["filePath"],
          url: messageModel.content?.toJson()["stickerUrl"],
          stickerName: messageModel.content?.toJson()["stickerName"] ?? '',
        );
      case MessageContentType.GIF:
        return ImageMessageWidget(
          onDownloadTap: onDownloadTap,
          filePath: messageModel.content?.toJson()["filePath"],
          fileName: messageModel.content?.toJson()["gifName"],
          url: messageModel.content?.toJson()["gifUrl"],
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
