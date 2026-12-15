import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';

import 'package:telware_cross_platform/features/chat/view/widget/chat_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

class ChatsList extends ConsumerWidget {
  final Function(ChatModel) onChatSelected;
  final ValueChanged<ChatModel>? onChatLongPressed;
  final Set<String> selectedChatIds;
  final bool isSelectionMode;

  const ChatsList({
    super.key,
    required this.onChatSelected,
    this.onChatLongPressed,
    this.selectedChatIds = const <String>{},
    this.isSelectionMode = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chatsList = ref.watch(chatsViewModelProvider);
    ChatKeys.resetChatTilePrefixSubvalue();

    return SliverList(
      key: ChatKeys.chatsListKey,
      delegate: SliverChildBuilderDelegate(
        (BuildContext context, int index) {
          final listKey = ValueKey(
              '${ChatKeys.chatTilePrefix.value + ChatKeys.chatTilePrefixSubvalue}$index');
          final tileKey = ValueKey('${ChatKeys.chatTilePrefix.value}$index');

          return _delegate(
            listKey,
            tileKey,
            chatsList[index],
            ref.read(userProvider)!.id!,
            selectedChatIds.contains(chatsList[index].id),
          );
        },
        childCount: chatsList.length,
      ),
    );
  }

  Widget _delegate(
    ValueKey listKey,
    ValueKey tileKey,
    ChatModel chat,
    String userID,
    bool isSelected,
  ) {
    final MessageModel fakeMessage = MessageModel(
      senderId: userID,
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      content: TextContent(chat.createdAt != null
          ? '${chat.type.type[0].toUpperCase()}${chat.type.type.substring(1)} created on ${chat.createdAt!.year}-${chat.createdAt!.month}-${chat.createdAt!.day}'
          : 'No messages yet'),
      timestamp: chat.lastMessageTimestamp ??
          chat.createdAt ??
          DateTime.fromMillisecondsSinceEpoch(0),
      userStates: {},
    );
    final message = chat.messages.isNotEmpty ? chat.messages.last : fakeMessage;

    return Container(
      key: listKey,
      child: ChatTileWidget(
        key: tileKey,
        chatModel: chat,
        displayMessage: message,
        sentByUser: message.senderId == userID,
        senderID: message.senderId,
        onChatSelected: onChatSelected,
        onChatLongPressed: onChatLongPressed,
        isSelectionMode: isSelectionMode,
        isSelected: isSelected,
      ),
    );
  }
}
