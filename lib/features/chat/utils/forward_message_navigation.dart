import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

/// Opens the existing Inbox route in destination-selection mode. This reuses
/// the native chat list and its existing ChatTile rows; no forward-only page
/// or second chat list is introduced.
Future<void> openForwardDestination({
  required BuildContext context,
  required WidgetRef ref,
  required String sourceRoomId,
  required List<MessageModel> messages,
}) async {
  if (messages.any((message) => (int.tryParse(message.id ?? '') ?? 0) <= 0)) {
    _showForwardNotice(
      context,
      'The selected message has not synced with the server yet.',
    );
    return;
  }
  if (messages.isEmpty || messages.length > 50) {
    _showForwardNotice(context, 'Select between 1 and 50 messages to forward.');
    return;
  }

  final validMessages = List<MessageModel>.unmodifiable(messages);
  final targetChat = await context.push<ChatModel>(
    Routes.inboxScreen,
    extra: <String, dynamic>{
      'forward_messages': validMessages,
      'excluded_chat_id': sourceRoomId,
    },
  );
  if (!context.mounted || targetChat == null) return;

  final targetRoomId = targetChat.id?.trim() ?? '';
  if (targetRoomId.isEmpty || targetRoomId == sourceRoomId.trim()) return;

  try {
    final result = await ref.read(chattingControllerProvider).forwardMessages(
          sourceRoomId: sourceRoomId,
          targetRoomId: targetRoomId,
          messages: validMessages,
        );
    if (!context.mounted) return;
    final count =
        int.tryParse((result['forwarded_count'] ?? '').toString()) ?? 0;
    _showForwardNotice(
      context,
      count == 1 ? 'Message forwarded.' : '$count messages forwarded.',
    );
  } catch (error) {
    if (!context.mounted) return;
    _showForwardNotice(context, 'Could not forward messages: $error');
  }
}

/// Opens the existing native chat and asks ChatScreen to fetch history around
/// the canonical source message ID supplied by the Web API.
Future<void> openForwardSourceMessage({
  required BuildContext context,
  required WidgetRef ref,
  required MessageModel message,
}) async {
  final sourceRoomId = message.forwardedFromSourceRoomId;
  final sourceMessageId = message.forwardedFromMessageId;
  if (sourceRoomId <= 0 || sourceMessageId <= 0) {
    _showForwardNotice(context, 'The original message is unavailable.');
    return;
  }
  if (message.forwardOrigin?.canOpen == false) {
    _showForwardNotice(context, 'The source of this message can no longer be opened.');
    return;
  }

  final chats = ref.read(chatsViewModelProvider.notifier);
  var sourceChat = chats.getChatById(sourceRoomId.toString());
  if (sourceChat == null) {
    await ref.read(chattingControllerProvider).getUserChats(forceRefresh: true);
    if (!context.mounted) return;
    sourceChat = ref
        .read(chatsViewModelProvider.notifier)
        .getChatById(sourceRoomId.toString());
  }
  if (sourceChat == null) {
    _showForwardNotice(context, 'The original conversation is no longer available.');
    return;
  }

  await context.push<void>(
    Routes.chatScreen,
    extra: <String, dynamic>{
      'chat': sourceChat,
      'message_id': sourceMessageId.toString(),
    },
  );
}

/// Lets the user choose a destination in the existing Inbox list and
/// forwards exactly one audio attachment, not every file in its source message.
Future<void> openForwardMusicTrackDestination({
  required BuildContext context,
  required String sourceRoomId,
  required int messageId,
  required int uploadId,
}) async {
  final sourceId = int.tryParse(sourceRoomId.trim()) ?? 0;
  if (sourceId <= 0 || messageId <= 0 || uploadId <= 0) {
    _showForwardNotice(context, 'This music track is not ready to forward.');
    return;
  }
  final targetChat = await context.push<ChatModel>(
    Routes.inboxScreen,
    extra: <String, dynamic>{
      'forward_music_track': <String, dynamic>{
        'source_room_id': sourceId,
        'message_id': messageId,
        'upload_id': uploadId,
      },
      'excluded_chat_id': sourceId.toString(),
    },
  );
  if (!context.mounted || targetChat == null) return;
  final targetRoomId = int.tryParse(targetChat.id ?? '') ?? 0;
  if (targetRoomId <= 0 || targetRoomId == sourceId) return;

  try {
    final result = await ProviderScope.containerOf(context, listen: false)
        .read(chattingControllerProvider)
        .forwardMusicTrack(
          sourceRoomId: sourceId.toString(),
          targetRoomId: targetRoomId.toString(),
          messageId: messageId,
          uploadId: uploadId,
        );
    if (!context.mounted) return;
    _showForwardNotice(
      context,
      (result['forwarded_count'] ?? 0) == 1
          ? 'Track forwarded.'
          : 'Could not confirm the forwarded track.',
    );
  } catch (error) {
    if (!context.mounted) return;
    _showForwardNotice(context, 'Could not forward this track: $error');
  }
}

/// Opens the chat at the source message. The upload ID is carried so the
/// destination route can retain attachment identity when a message has files.
Future<void> openMusicTrackInChat({
  required BuildContext context,
  required String roomId,
  required String messageId,
  required int uploadId,
}) async {
  final sourceRoomId = int.tryParse(roomId.trim()) ?? 0;
  final sourceMessageId = int.tryParse(messageId.trim()) ?? 0;
  if (sourceRoomId <= 0 || sourceMessageId <= 0 || uploadId <= 0) {
    _showForwardNotice(context, 'The original music message is unavailable.');
    return;
  }
  await context.push<void>(
    Routes.chatScreen,
    extra: <String, dynamic>{
      'chat_id': sourceRoomId.toString(),
      'message_id': sourceMessageId.toString(),
      'upload_id': uploadId,
    },
  );
}

void _showForwardNotice(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(message)),
  );
}
