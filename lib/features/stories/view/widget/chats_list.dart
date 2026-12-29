import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/archive_swipe_widgets.dart';
import 'package:telware_cross_platform/features/chat/utils/pinned_chat_order.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

class ChatsList extends ConsumerWidget {
  final Function(ChatModel) onChatSelected;
  final ValueChanged<ChatModel>? onChatLongPressed;
  final Set<String> selectedChatIds;
  final bool isSelectionMode;
  final bool isSavingPinnedChatOrder;
  final List<String>? pinnedChatOrderOverride;
  final void Function(int oldIndex, int newIndex)? onPinnedChatReorder;
  final bool isArchivedView;
  final bool isForwardDestinationMode;
  final String? excludedChatId;
  final bool archiveFolderHidden;
  final double archiveFolderRevealProgress;
  final bool archivePullSettling;
  final VoidCallback? onArchiveFolderTap;
  final VoidCallback? onHideArchiveFolder;
  final Future<void> Function(ChatModel chat, bool isArchived)?
      onChatArchiveRequested;

  const ChatsList({
    super.key,
    required this.onChatSelected,
    this.onChatLongPressed,
    this.selectedChatIds = const <String>{},
    this.isSelectionMode = false,
    this.isSavingPinnedChatOrder = false,
    this.pinnedChatOrderOverride,
    this.onPinnedChatReorder,
    this.isArchivedView = false,
    this.isForwardDestinationMode = false,
    this.excludedChatId,
    this.archiveFolderHidden = false,
    this.archiveFolderRevealProgress = 0,
    this.archivePullSettling = false,
    this.onArchiveFolderTap,
    this.onHideArchiveFolder,
    this.onChatArchiveRequested,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allChats = ref.watch(chatsViewModelProvider)
        .where((chat) => !isForwardDestinationMode || chat.id != excludedChatId)
        .toList(growable: false);
    final currentUserId = ref.watch(userProvider)?.id ?? '';
    ChatKeys.resetChatTilePrefixSubvalue();

    final archivedChats = allChats
        .where((chat) => chat.isArchived)
        .toList(growable: false);
    final visibleChats = isArchivedView
        ? archivedChats
        : allChats.where((chat) => !chat.isArchived).toList(growable: false);

    final pinnedChats = visibleChats
        .where((chat) => chat.isPinned)
        .toList()
      ..sort(_comparePinnedChats);

    final override = isArchivedView ? null : pinnedChatOrderOverride;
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

    final otherChats = visibleChats
        .where((chat) => !chat.isPinned)
        .toList(growable: false);

    final slivers = <Widget>[];

    if (!isArchivedView && archivedChats.isNotEmpty) {
      final unreadCount = archivedChats.fold<int>(
        0,
        (total, chat) => total + chat.unreadMessagesCount,
      );
      final previewNames = archivedChats
          .map((chat) => chat.title.trim())
          .where((title) => title.isNotEmpty)
          .take(3)
          .toList(growable: false);
      final remainingCount = archivedChats.length - previewNames.length;
      final previewText = previewNames.isEmpty
          ? '${archivedChats.length} chats'
          : '${previewNames.join(', ')}'
              '${remainingCount > 0 ? ', +$remainingCount' : ''}';
      final archiveContent = !archiveFolderHidden
          ? ArchiveFolderTile(
              chatCount: archivedChats.length,
              unreadCount: unreadCount,
              previewText: previewText,
              onTap: onArchiveFolderTap ?? () {},
              onHide: onHideArchiveFolder ?? () {},
            )
          : archiveFolderRevealProgress > 0 || archivePullSettling
              ? ArchivePullRevealBanner(
                  height: ArchivePullRevealBanner.maxHeight *
                      archiveFolderRevealProgress.clamp(0.0, 1.0),
                )
              : null;

      if (archiveContent != null) {
        slivers.add(
          SliverToBoxAdapter(
            child: AnimatedSize(
              duration: archivePullSettling
                  ? const Duration(milliseconds: 180)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: archiveContent,
            ),
          ),
        );
      }
    }

    if (isArchivedView && visibleChats.isEmpty) {
      slivers.add(
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.archive_outlined,
                      size: 54, color: ZenoraThemeColors.of(context).secondaryText),
                  SizedBox(height: 14),
                  Text(
                    'No archived chats',
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Chats you archive will appear here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).secondaryText,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (pinnedChats.isNotEmpty) {
      final canReorderPinned = isSelectionMode && !isArchivedView && !isForwardDestinationMode;
      if (canReorderPinned) {
        slivers.add(
          SliverReorderableList(
            itemCount: pinnedChats.length,
            onReorder: onPinnedChatReorder ?? (_, __) {},
            itemBuilder: (context, index) {
              final chat = pinnedChats[index];
              final isSelected = selectedChatIds.contains(chat.id);
              final row = _buildChatRow(
                chat,
                currentUserId,
                isSelected,
                index,
                isArchivedView,
              );
              if (!PinnedChatOrder.canStartPinnedChatDrag(
                isSelectionMode: isSelectionMode,
                isSaving: isSavingPinnedChatOrder,
              )) {
                return row;
              }
              return ReorderableDelayedDragStartListener(
                key: ValueKey<String>('chat-row-${chat.id ?? 'unknown'}'),
                index: index,
                child: row,
              );
            },
          ),
        );
      } else {
        slivers.add(
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _buildChatRow(
                pinnedChats[index],
                currentUserId,
                selectedChatIds.contains(pinnedChats[index].id),
                index,
                isArchivedView,
              ),
              childCount: pinnedChats.length,
            ),
          ),
        );
      }
    }

    if (otherChats.isNotEmpty) {
      slivers.add(
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) => _buildChatRow(
              otherChats[index],
              currentUserId,
              selectedChatIds.contains(otherChats[index].id),
              pinnedChats.length + index,
              isArchivedView,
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
    int index,
    bool isArchivedView,
  ) {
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

    final row = Container(
      key: listKey,
      child: ChatTileWidget(
        key: tileKey,
        chatModel: chat,
        displayMessage: message,
        sentByUser: message.senderId == userId,
        senderID: message.senderId,
        onChatSelected: onChatSelected,
        onChatLongPressed: onChatLongPressed,
        isSelectionMode: isSelectionMode,
        isSelected: isSelected,
      ),
    );

    if (isSelectionMode ||
        chat.isSavedMessages ||
        onChatArchiveRequested == null) {
      return row;
    }

    return ChatArchiveSwipeAction(
      key: ValueKey<String>('chat-archive-swipe-${chat.id ?? 'unknown'}'),
      isArchived: isArchivedView,
      onAction: () => onChatArchiveRequested!(chat, isArchivedView),
      child: row,
    );
  }
}
