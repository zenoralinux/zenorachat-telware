import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';

import 'package:telware_cross_platform/features/chat/view/widget/chat_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

class ChatsList extends ConsumerWidget {
  final Function(ChatModel) onChatSelected;
  final ValueChanged<ChatModel>? onChatLongPressed;
  final Set<String> selectedChatIds;
  final bool isSelectionMode;
  final bool isPinReorderMode;
  final List<String>? pinnedChatOrderOverride;
  final void Function(int oldIndex, int newIndex)? onPinnedChatReorder;

  const ChatsList({
    super.key,
    required this.onChatSelected,
    this.onChatLongPressed,
    this.selectedChatIds = const <String>{},
    this.isSelectionMode = false,
    this.isPinReorderMode = false,
    this.pinnedChatOrderOverride,
    this.onPinnedChatReorder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chats = ref.watch(chatsViewModelProvider);
    final currentUserId = ref.watch(userProvider)?.id ?? '';
    ChatKeys.resetChatTilePrefixSubvalue();

    final pinnedChats = chats
        .where((chat) => chat.isPinned && !chat.isArchived)
        .toList()
      ..sort(_comparePinnedChats);

    final override = pinnedChatOrderOverride;
    if (override != null && override.isNotEmpty) {
      final order = <String, int>{
        for (var index = 0; index < override.length; index++)
          override[index]: index,
      };
      pinnedChats.sort((a, b) {
        final aOrder = order[a.id] ?? order.length + a.pinOrder;
        final bOrder = order[b.id] ?? order.length + b.pinOrder;
        return aOrder.compareTo(bOrder);
      });
    }

    final otherChats = chats
        .where((chat) => !chat.isPinned || chat.isArchived)
        .toList(growable: false);

    final slivers = <Widget>[];
    if (pinnedChats.isNotEmpty) {
      if (isPinReorderMode) {
        slivers.add(
          SliverReorderableList(
            itemCount: pinnedChats.length,
            onReorder: onPinnedChatReorder ?? (_, __) {},
            itemBuilder: (context, index) {
              final chat = pinnedChats[index];
              return ReorderableDelayedDragStartListener(
                key: ValueKey<String>('pinned-chat-drag-${chat.id ?? index}'),
                index: index,
                child: _buildChatRow(
                  chat,
                  currentUserId,
                  selectedChatIds.contains(chat.id),
                  index,
                  isPinReorderMode: true,
                ),
              );
            },
          ),
        );
      } else {
        slivers.add(
          SliverList(
            key: ChatKeys.chatsListKey,
            delegate: SliverChildBuilderDelegate(
              (context, index) => _buildChatRow(
                pinnedChats[index],
                currentUserId,
                selectedChatIds.contains(pinnedChats[index].id),
                index,
              ),
              childCount: pinnedChats.length,
            ),
          ),
        );
      }
    }

    if (pinnedChats.isNotEmpty && otherChats.isNotEmpty) {
      slivers.add(
        const SliverToBoxAdapter(child: _PinnedChatsDivider()),
      );
    }

    if (otherChats.isNotEmpty) {
      slivers.add(
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) => _buildChatRow(
              otherChats[index],
              currentUserId,
              selectedChatIds.contains(otherChats[index].id),
              index,
              isPinReorderMode: isPinReorderMode,
            ),
            childCount: otherChats.length,
          ),
        ),
      );
    }

    return SliverMainAxisGroup(key: ChatKeys.chatsListKey, slivers: slivers);
  }

  int _comparePinnedChats(ChatModel a, ChatModel b) {
    if (a.pinOrder == 0 && b.pinOrder != 0) return 1;
    if (b.pinOrder == 0 && a.pinOrder != 0) return -1;
    return a.pinOrder.compareTo(b.pinOrder);
  }

  Widget _buildChatRow(
    ChatModel chat,
    String userId,
    bool isSelected,
    int index, {
    bool isPinReorderMode = false,
  }) {
    ChatKeys.resetChatTilePrefixSubvalue();
    final listKey = ValueKey<String>('chat-row-${chat.id ?? 'unknown'}');
    final tileKey = ValueKey<String>('${ChatKeys.chatTilePrefix.value}$index');

    final fakeMessage = MessageModel(
      senderId: userId,
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      content: TextContent(
        chat.createdAt != null
            ? '${chat.type.type[0].toUpperCase()}${chat.type.type.substring(1)} created on ${chat.createdAt!.year}-${chat.createdAt!.month}-${chat.createdAt!.day}'
            : 'No messages yet',
      ),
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
        sentByUser: message.senderId == userId,
        senderID: message.senderId,
        onChatSelected: onChatSelected,
        onChatLongPressed:
            isPinReorderMode ? null : onChatLongPressed,
        isSelectionMode: isSelectionMode,
        isSelected: isSelected,
        isPinReorderMode: isPinReorderMode,
      ),
    );
  }
}

class _PinnedChatsDivider extends StatelessWidget {
  const _PinnedChatsDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(76, 2, 20, 2),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 1,
              color: Palette.quaternary.withOpacity(0.75),
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'گفتگوهای دیگر',
            style: TextStyle(
              color: Palette.accentText,
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
