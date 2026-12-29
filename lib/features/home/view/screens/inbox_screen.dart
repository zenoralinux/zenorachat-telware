import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hive/hive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/feature_flags.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_bulk_action_plan.dart';
import 'package:telware_cross_platform/features/chat/utils/pinned_chat_order.dart';
import 'package:telware_cross_platform/features/chat/view/screens/create_chat_screen.dart';
import 'package:telware_cross_platform/features/chat/view/widget/call_overlay_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/home/view/widget/drawer.dart';
import 'package:telware_cross_platform/features/home/view/widget/colapsed_expaned_stories.dart';
import 'package:telware_cross_platform/features/stories/view/widget/chats_list.dart';

class InboxScreen extends ConsumerStatefulWidget {
  static const String route = '/inbox-screen';
  final Function(ChatModel) onChatSelected;
  final bool archivedOnly;
  final List<MessageModel>? forwardMessages;
  final Map<String, dynamic>? forwardMusicTrack;
  final String? excludedChatId;
  final bool initializeController;
  const InboxScreen({
    super.key,
    required this.onChatSelected,
    this.archivedOnly = false,
    this.forwardMessages,
    this.forwardMusicTrack,
    this.excludedChatId,
    this.initializeController = true,
  });

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  final ScrollController _scrollController = ScrollController();
  final Set<String> _selectedChatIds = <String>{};
  bool isAppBarCollapsed = false;
  bool _bulkActionInProgress = false;
  List<String>? _pinnedChatOrderOverride;
  bool _archiveFolderHidden = false;
  String? _archiveVisibilityUserId;
  String? _archiveVisibilityLoadingUserId;
  int _archiveVisibilityRequest = 0;
  double _archivePullDistance = 0;
  bool _archivePullThresholdFeedback = false;
  bool _archivePullSettling = false;

  static const double _archivePullRevealHeight = 72;
  static const double _archivePullRevealThreshold = 52;
  static const Duration _archivePullSettleDuration =
      Duration(milliseconds: 180);

  bool get _isSelectionMode => _selectedChatIds.isNotEmpty;
  bool get _isForwardDestinationMode =>
      widget.forwardMessages?.isNotEmpty == true ||
      widget.forwardMusicTrack != null;

  @override
  void initState() {
    super.initState();
    if (FeatureFlags.storiesEnabled) {
      _scrollController.addListener(_scrollListener);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.archivedOnly) return;
      if (widget.initializeController) {
        ref.read(chattingControllerProvider).init();
      }
      _loadArchiveFolderVisibility(ref.read(userProvider)?.id);
    });
  }

  Future<void> _loadArchiveFolderVisibility(String? rawUserId) async {
    final userId = rawUserId?.trim() ?? '';
    if (_archiveVisibilityUserId == userId ||
        _archiveVisibilityLoadingUserId == userId) {
      return;
    }
    _archiveVisibilityLoadingUserId = userId;
    final request = ++_archiveVisibilityRequest;
    var hidden = false;
    if (userId.isNotEmpty) {
      try {
        hidden = Hive.box<bool>('zenora-archive-preferences')
                .get('zenora_chat_archive_folder_hidden_v1_$userId',
                    defaultValue: false) ??
            false;
      } catch (error) {
        debugPrint('Archive folder preference could not be loaded: $error');
      }
    }
    if (!mounted || request != _archiveVisibilityRequest) return;
    setState(() {
      _archiveVisibilityUserId = userId;
      _archiveVisibilityLoadingUserId = null;
      _archiveFolderHidden = hidden;
    });
  }

  Future<void> _setArchiveFolderHidden(
    bool hidden, {
    bool provideFeedback = true,
  }) async {
    if (_archiveFolderHidden == hidden) return;
    setState(() => _archiveFolderHidden = hidden);
    if (provideFeedback) HapticFeedback.selectionClick();
    final userId = _archiveVisibilityUserId?.trim() ?? '';
    if (userId.isEmpty) return;
    try {
      await Hive.box<bool>('zenora-archive-preferences').put(
        'zenora_chat_archive_folder_hidden_v1_$userId',
        hidden,
      );
    } catch (error) {
      debugPrint('Archive folder preference could not be saved: $error');
    }
  }

  Future<void> _openArchivedChatsView() async {
    if (widget.archivedOnly || _bulkActionInProgress) return;
    HapticFeedback.selectionClick();
    if (_isForwardDestinationMode) {
      final selected = await context.push<ChatModel>(
        Routes.archiveChatsScreen,
        extra: <String, dynamic>{
          'forward_messages': widget.forwardMessages,
          'forward_music_track': widget.forwardMusicTrack,
          'excluded_chat_id': widget.excludedChatId,
        },
      );
      if (selected != null && mounted) context.pop(selected);
      return;
    }
    context.push(Routes.archiveChatsScreen, extra: widget.onChatSelected);
  }

  Future<void> _handleArchiveSwipe(
    ChatModel chat,
    bool isCurrentlyArchived,
  ) async {
    if (_bulkActionInProgress) {
      throw StateError('Another chat action is in progress.');
    }
    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (roomId <= 0 || chat.isSavedMessages) {
      throw StateError('This chat cannot be archived.');
    }
    final action = isCurrentlyArchived ? 'unarchive' : 'archive';
    setState(() => _bulkActionInProgress = true);
    try {
      await ref.read(chattingControllerProvider).performBulkChatAction(
            action: action,
            roomIds: <String>[roomId.toString()],
          );
      if (mounted) _showArchiveUndoNotice(action, <ChatModel>[chat]);
    } catch (error) {
      if (mounted) {
        _showNotice(
          '${action == 'archive' ? 'Archive' : 'Restore'} failed: $error',
          isError: true,
        );
      }
      rethrow;
    } finally {
      if (mounted) setState(() => _bulkActionInProgress = false);
    }
  }

  void _showArchiveUndoNotice(String action, List<ChatModel> chats) {
    final message = action == 'archive'
        ? 'Chat moved to Archived Chats.'
        : 'Chat restored to the main list.';
    final undoAction =
        action == 'archive' ? 'unarchive_restore' : 'archive';
    final roomIds = chats
        .map((chat) => int.tryParse(chat.id ?? '') ?? 0)
        .where((id) => id > 0)
        .toList(growable: false);
    if (!mounted || roomIds.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 5),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'UNDO',
            onPressed: () => _undoArchiveAction(undoAction, roomIds),
          ),
        ),
      );
  }

  Future<void> _undoArchiveAction(
    String action,
    List<int> roomIds,
  ) async {
    if (_bulkActionInProgress || roomIds.isEmpty) return;
    setState(() => _bulkActionInProgress = true);
    try {
      await ref.read(chattingControllerProvider).performBulkChatAction(
            action: action,
            roomIds: roomIds.map((id) => id.toString()).toList(growable: false),
          );
      if (mounted) {
        _showNotice(
          action == 'unarchive_restore'
              ? 'Chat restored.'
              : 'Chat moved back to Archived Chats.',
        );
      }
    } catch (error) {
      if (mounted) _showNotice('Undo failed: $error', isError: true);
    } finally {
      if (mounted) setState(() => _bulkActionInProgress = false);
    }
  }

  bool _scrollListener() {
    const double appBarHeight = 35.0;
    if (_scrollController.offset > appBarHeight && !isAppBarCollapsed) {
      return isAppBarCollapsed = true;
    } else if (_scrollController.offset <= appBarHeight && isAppBarCollapsed) {
      return isAppBarCollapsed = false;
    }
    return isAppBarCollapsed;
  }

  bool _handleArchivePullNotification(ScrollNotification notification) {
    if (_archivePullSettling) return true;
    if (widget.archivedOnly ||
        !_archiveFolderHidden ||
        _isSelectionMode ||
        _isForwardDestinationMode ||
        _bulkActionInProgress) {
      return false;
    }
    if (notification.depth != 0 ||
        !ref.read(chatsViewModelProvider).any((chat) => chat.isArchived)) {
      return false;
    }

    final metrics = notification.metrics;
    final isAtTop = metrics.axisDirection == AxisDirection.down &&
        metrics.extentBefore <= 0.5 &&
        metrics.pixels <= metrics.minScrollExtent + 0.5;

    if (notification is OverscrollNotification &&
        isAtTop &&
        notification.overscroll < 0) {
      final nextDistance = (_archivePullDistance +
              notification.overscroll.abs() * 0.9)
          .clamp(0.0, _archivePullRevealHeight)
          .toDouble();

      if (!_archivePullThresholdFeedback &&
          nextDistance >= _archivePullRevealThreshold) {
        HapticFeedback.mediumImpact();
        _archivePullThresholdFeedback = true;
      }
      if (nextDistance != _archivePullDistance) {
        setState(() => _archivePullDistance = nextDistance);
      }
      // This is the one supported pull-down action on the inbox. Stop the
      // notification here so a parent refresh indicator cannot claim it.
      return true;
    }

    if (notification is ScrollEndNotification && _archivePullDistance > 0) {
      final shouldReveal =
          _archivePullDistance >= _archivePullRevealThreshold;
      _completeArchivePull(shouldReveal);
      return true;
    }
    return false;
  }

  void _completeArchivePull(bool shouldReveal) {
    if (_archivePullSettling || !mounted) return;
    setState(() {
      _archivePullDistance =
          shouldReveal ? _archivePullRevealHeight : 0;
      _archivePullThresholdFeedback = false;
      _archivePullSettling = true;
    });
    unawaited(_settleArchivePull(shouldReveal));
  }

  Future<void> _settleArchivePull(bool shouldReveal) async {
    await Future<void>.delayed(_archivePullSettleDuration);
    if (!mounted) return;

    if (shouldReveal) {
      await _setArchiveFolderHidden(false, provideFeedback: false);
      if (!mounted) return;
      // Let AnimatedSize morph the blue pull strip into the real archive row.
      await Future<void>.delayed(_archivePullSettleDuration);
      if (!mounted) return;
    }

    setState(() {
      _archivePullDistance = 0;
      _archivePullSettling = false;
    });
  }

  @override
  void dispose() {
    if (FeatureFlags.storiesEnabled) {
      _scrollController.removeListener(_scrollListener);
    }
    _scrollController.dispose();
    super.dispose();
  }

  List<ChatModel> _selectedChats(Iterable<ChatModel> chats) =>
      chats.where((chat) => _selectedChatIds.contains(chat.id)).toList();

  void _toggleChatSelection(ChatModel chat) {
    final id = chat.id?.trim() ?? '';
    if (id.isEmpty || _bulkActionInProgress) return;
    setState(() {
      if (_selectedChatIds.contains(id)) {
        _selectedChatIds.remove(id);
      } else {
        _selectedChatIds.add(id);
      }
    });
    HapticFeedback.selectionClick();
  }

  void _handleChatTap(ChatModel chat) {
    if (_isForwardDestinationMode) {
      if (chat.id == widget.excludedChatId) return;
      context.pop(chat);
      return;
    }
    if (_isSelectionMode) {
      _toggleChatSelection(chat);
      return;
    }
    widget.onChatSelected(chat);
  }

  void _exitSelectionMode() {
    if (_selectedChatIds.isEmpty || !mounted) return;
    setState(_selectedChatIds.clear);
    HapticFeedback.selectionClick();
  }

  void _selectAllVisibleChats(List<ChatModel> chats) {
    if (chats.isEmpty) return;
    final visibleIds = chats
        .map((chat) => chat.id ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();
    setState(() {
      final allSelected =
          visibleIds.isNotEmpty && visibleIds.every(_selectedChatIds.contains);
      if (allSelected) {
        _selectedChatIds.removeAll(visibleIds);
      } else {
        _selectedChatIds.addAll(visibleIds);
      }
    });
    HapticFeedback.selectionClick();
  }

  void _showNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? ZenoraThemeColors.of(context).error : ZenoraThemeColors.of(context).composerSurface,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<void> _confirmDelete(List<ChatModel> selectedChats) async {
    final deletable = ChatBulkActionPlan.deletableChats(selectedChats);
    if (deletable.isEmpty) {
      _showNotice('You cannot leave a group or channel that you own.', isError: true);
      return;
    }

    final directMessageCount =
        deletable.where(ChatBulkActionPlan.isDirectMessage).length;
    final savedCount =
        deletable.where(ChatBulkActionPlan.isSavedMessages).length;
    final roomCount = deletable
        .where((chat) =>
            chat.type == ChatType.group || chat.type == ChatType.channel)
        .length;
    final skippedOwners = selectedChats.length - deletable.length;
    var deleteDirectMessagesForBoth = false;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ZenoraThemeColors.of(context).composerSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            20 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              SizedBox(height: 18),
              Row(
                children: [
                  Icon(Icons.delete_outline, color: ZenoraThemeColors.of(context).error, size: 26),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Delete / leave selected chats',
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).composerText,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8),
              Text(
                '${deletable.length} chat(s) selected for this action.',
                style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText),
              ),
              SizedBox(height: 14),
              if (directMessageCount > 0)
                _DeleteCountRow(
                  icon: Icons.person_outline,
                  label: 'Private chats',
                  count: directMessageCount,
                ),
              if (roomCount > 0)
                _DeleteCountRow(
                  icon: Icons.groups_2_outlined,
                  label: 'Groups and channels — leave only',
                  count: roomCount,
                ),
              if (savedCount > 0)
                _DeleteCountRow(
                  icon: Icons.bookmark_border,
                  label: 'Saved Messages — clear history',
                  count: savedCount,
                ),
              if (skippedOwners > 0) ...[
                SizedBox(height: 8),
                Text(
                  '$skippedOwners owned group(s) or channel(s) will be skipped.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).warning, fontSize: 12),
                ),
              ],
              if (directMessageCount > 0) ...[
                Divider(height: 24, color: ZenoraThemeColors.of(context).divider),
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setSheetState(
                    () => deleteDirectMessagesForBoth = !deleteDirectMessagesForBoth,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 22,
                          height: 22,
                          margin: const EdgeInsetsDirectional.only(end: 11, top: 2),
                          decoration: BoxDecoration(
                            color: deleteDirectMessagesForBoth
                                ? Theme.of(context).colorScheme.primary
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: deleteDirectMessagesForBoth
                                  ? Theme.of(context).colorScheme.primary
                                  : ZenoraThemeColors.of(context).composerSecondaryText,
                              width: 1.4,
                            ),
                          ),
                          child: deleteDirectMessagesForBoth
                              ? Icon(Icons.check_rounded,
                                  size: 15, color: Colors.white)
                              : null,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Delete messages for both participants',
                                style: TextStyle(
                                  color: ZenoraThemeColors.of(context).composerText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'Messages in $directMessageCount private chat(s) will be deleted for both participants.',
                                style: TextStyle(
                                  color: ZenoraThemeColors.of(context).composerSecondaryText,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              SizedBox(height: 6),
              Text(
                directMessageCount > 0
                    ? 'By default, private chats are deleted only from your account. Groups and channels are only left.'
                    : 'Groups and channels are only left; their messages are not deleted.',
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).composerSecondaryText,
                  fontSize: 12,
                ),
              ),
              SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _CapsuleActionButton(
                      label: 'Cancel',
                      icon: Icons.close_rounded,
                      backgroundColor: ZenoraThemeColors.of(context).composerSurface,
                      foregroundColor: ZenoraThemeColors.of(context).composerText,
                      onTap: () => Navigator.of(sheetContext).pop(false),
                    ),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: _CapsuleActionButton(
                      label: 'Delete / Leave',
                      icon: Icons.delete_outline_rounded,
                      backgroundColor: ZenoraThemeColors.of(context).error,
                      foregroundColor: Colors.white,
                      onTap: () => Navigator.of(sheetContext).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed == true) {
      await _runBulkAction(
        'delete',
        targetChats: deletable,
        deleteDirectMessagesForBoth: deleteDirectMessagesForBoth,
      );
    }
  }

  Future<void> _showPinLimitDialog() async {
    final pinnedChats = ref
        .read(chatsViewModelProvider)
        .where((chat) => chat.isPinned && !chat.isArchived)
        .toList()
      ..sort((a, b) => a.pinOrder.compareTo(b.pinOrder));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetContext).size.height * 0.76,
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        decoration: BoxDecoration(
          color: ZenoraThemeColors.of(context).composerSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(color: ZenoraThemeColors.of(context).divider.withOpacity(0.9)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(0.55),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.push_pin_rounded,
                      color: Theme.of(context).colorScheme.primary, size: 21),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Pin limit reached',
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).composerText,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10),
            Text(
              'You can pin up to 3 chats in the main list. Unpin an existing chat to make room.',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).composerSecondaryText,
                height: 1.5,
                fontSize: 12,
              ),
            ),
            SizedBox(height: 14),
            Row(
              children: List<Widget>.generate(
                3,
                (index) => Expanded(
                  child: Container(
                    height: 5,
                    margin: EdgeInsetsDirectional.only(
                      end: index == 2 ? 0 : 7,
                    ),
                    decoration: BoxDecoration(
                      color: index < pinnedChats.length
                          ? Theme.of(context).colorScheme.primary
                          : ZenoraThemeColors.of(context).divider,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: 13),
            if (pinnedChats.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'No pinned chats were found. Refresh the list and try again.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText, fontSize: 13),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: pinnedChats.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: ZenoraThemeColors.of(context).divider),
                  itemBuilder: (context, index) {
                    final chat = pinnedChats[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: ZenoraThemeColors.of(context).composerSurface,
                            child: Text(
                              chat.title.trim().isEmpty
                                  ? '?'
                                  : chat.title.trim().characters.first,
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).composerText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  chat.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ZenoraThemeColors.of(context).composerText,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(height: 3),
                                Text(
                                  'Position ${index + 1}',
                                  style: TextStyle(
                                    color: ZenoraThemeColors.of(context).composerSecondaryText,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: _bulkActionInProgress
                                ? null
                                : () async {
                                    Navigator.of(sheetContext).pop();
                                    await _runBulkAction(
                                      'unpin',
                                      targetChats: <ChatModel>[chat],
                                      clearSelectionOnSuccess: false,
                                    );
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: ZenoraThemeColors.of(context).composerSurface,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: ZenoraThemeColors.of(context).divider),
                              ),
                              child: Text(
                                'Unpin',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            SizedBox(height: 15),
            SizedBox(
              width: double.infinity,
              child: _CapsuleActionButton(
                label: 'Got it',
                icon: Icons.check_rounded,
                backgroundColor: ZenoraThemeColors.of(context).composerSurface,
                foregroundColor: ZenoraThemeColors.of(context).composerText,
                onTap: () => Navigator.of(sheetContext).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _runBulkAction(
    String action, {
    List<ChatModel>? targetChats,
    bool deleteDirectMessagesForBoth = false,
    bool clearSelectionOnSuccess = true,
  }) async {
    if (_bulkActionInProgress) return;
    final selected = targetChats ??
        _selectedChats(ref.read(chatsViewModelProvider));
    if (selected.isEmpty) return;

    final targets = action == 'delete'
        ? ChatBulkActionPlan.deletableChats(selected)
        : selected;
    if (targets.isEmpty) {
      _showNotice('No eligible chats in the current selection.',
          isError: true);
      return;
    }
    if (targets.length > 500) {
      _showNotice('A maximum of 500 chats can be processed at once.',
          isError: true);
      return;
    }

    final roomIds = targets
        .map((chat) => int.tryParse(chat.id ?? '') ?? 0)
        .where((id) => id > 0)
        .toList(growable: false);
    if (roomIds.length != targets.length) {
      _showNotice('One of the selected chat IDs is invalid.',
          isError: true);
      return;
    }

    final scopes = action == 'delete'
        ? ChatBulkActionPlan.deleteScopes(
            targets,
            deleteDirectMessagesForBoth: deleteDirectMessagesForBoth,
          )
        : const <String, String>{};

    setState(() => _bulkActionInProgress = true);
    try {
      await ref.read(chattingControllerProvider).performBulkChatAction(
            action: action,
            roomIds: roomIds.map((id) => id.toString()).toList(growable: false),
            deleteScopes: scopes,
          );
      if (!mounted) return;

      if (clearSelectionOnSuccess) _exitSelectionMode();
      if (action == 'archive' || action == 'unarchive') {
        _showArchiveUndoNotice(action, targets);
      } else {
        final successText = switch (action) {
          'delete' => deleteDirectMessagesForBoth
              ? 'Chats deleted; private messages were removed for both participants.'
              : 'Delete / leave operation completed.',
          'pin' => 'Selected chats pinned.',
          'unpin' => 'Selected chats unpinned.',
          'mute' => 'Notifications muted for selected chats.',
          'unmute' => 'Notifications enabled for selected chats.',
          'unarchive_restore' => 'Archived chats restored.',
          _ => 'Action completed.',
        };
        _showNotice(successText);
      }
    } catch (error) {
      if (!mounted) return;
      if (action == 'pin' && error.toString().contains('PIN_LIMIT_REACHED')) {
        setState(() => _bulkActionInProgress = false);
        await _showPinLimitDialog();
      } else if (error.toString().contains('ROOM_OWNER_CANNOT_LEAVE')) {
        _showNotice('You cannot leave a group or channel that you own.',
            isError: true);
      } else {
        _showNotice('Chat action failed: $error', isError: true);
      }
    } finally {
      if (mounted) setState(() => _bulkActionInProgress = false);
    }
  }

  List<ChatModel> _currentPinnedChatsInVisualOrder() {
    final pinned = ref
        .read(chatsViewModelProvider)
        .where((chat) => chat.isPinned && !chat.isArchived)
        .toList()
      ..sort((a, b) {
        if (a.pinOrder == 0 && b.pinOrder != 0) return 1;
        if (b.pinOrder == 0 && a.pinOrder != 0) return -1;
        return a.pinOrder.compareTo(b.pinOrder);
      });

    final override = _pinnedChatOrderOverride;
    if (override == null) return pinned;
    final positions = <String, int>{
      for (var index = 0; index < override.length; index++)
        override[index]: index,
    };
    pinned.sort((a, b) =>
        (positions[a.id] ?? positions.length + a.pinOrder)
            .compareTo(positions[b.id] ?? positions.length + b.pinOrder));
    return pinned;
  }

  Future<void> _handlePinnedChatsReordered(
    int oldIndex,
    int newIndex,
  ) async {
    if (!_isSelectionMode || _bulkActionInProgress) return;
    final current = _currentPinnedChatsInVisualOrder();
    if (oldIndex < 0 ||
        oldIndex >= current.length ||
        newIndex < 0 ||
        newIndex > current.length) {
      return;
    }

    final reordered = PinnedChatOrder.reorder(
      current,
      oldIndex,
      newIndex,
    );
    final orderedIds = reordered
        .map((chat) => chat.id ?? '')
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    if (orderedIds.length != current.length ||
        orderedIds.asMap().entries.every(
          (entry) => entry.value == (current[entry.key].id ?? ''),
        )) {
      return;
    }

    setState(() {
      _pinnedChatOrderOverride = orderedIds;
      _bulkActionInProgress = true;
    });
    HapticFeedback.selectionClick();

    try {
      await ref
          .read(chattingControllerProvider)
          .reorderPinnedChats(orderedIds);
      if (!mounted) return;
      setState(() {
        _pinnedChatOrderOverride = null;
        _bulkActionInProgress = false;
      });
      _showNotice('Pinned chat order saved.');
    } catch (error) {
      await ref.read(chattingControllerProvider).getUserChats(forceRefresh: true);
      if (!mounted) return;
      setState(() {
        _pinnedChatOrderOverride = null;
        _bulkActionInProgress = false;
      });
      _showNotice('Failed to save pinned chat order: $error', isError: true);
    }
  }

  Future<void> _filterSelectedGroup(ChatModel chat) async {
    final id = chat.id;
    if (id == null || chat.type != ChatType.group) return;
    _exitSelectionMode();
    if (chat.isFiltered) {
      await ref.read(chattingControllerProvider).unFilterGroup(chatId: id);
    } else {
      await ref.read(chattingControllerProvider).filterGroup(chatId: id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsViewModelProvider);
    final currentUserId = ref.watch(userProvider)?.id?.trim() ?? '';
    if (!widget.archivedOnly &&
        _archiveVisibilityUserId != currentUserId &&
        _archiveVisibilityLoadingUserId != currentUserId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadArchiveFolderVisibility(currentUserId);
      });
    }
    final selectedChats = _selectedChats(chats);
    final selectionMode = _isSelectionMode;
    final isAdmin = ref.watch(userProvider)?.isAdmin == true;
    final allSelectedPinned = selectedChats.isNotEmpty &&
        selectedChats.every((chat) => chat.isPinned);
    final allSelectedMuted = selectedChats.isNotEmpty &&
        selectedChats.every((chat) => chat.isMuted);
    final allSelectedArchived = selectedChats.isNotEmpty &&
        selectedChats.every((chat) => chat.isArchived);
    final containsSavedMessages =
        selectedChats.any((chat) => chat.isSavedMessages);
    final visibleChats = chats
        .where((chat) =>
            chat.isArchived == widget.archivedOnly &&
            (!_isForwardDestinationMode || chat.id != widget.excludedChatId))
        .toList(growable: false);

    return LayoutBuilder(
      builder: (context, constraints) {
        return PopScope<void>(
          canPop: !selectionMode,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && selectionMode && !_bulkActionInProgress) {
              _exitSelectionMode();
            }
          },
          child: Scaffold(
            drawer: widget.archivedOnly || _isForwardDestinationMode ? null : const AppDrawer(),
          floatingActionButton:
              !FeatureFlags.storiesEnabled ||
                      kIsWeb ||
                      selectionMode ||
                      _isForwardDestinationMode ||
                      widget.archivedOnly
                  ? const SizedBox.shrink()
                  : FloatingActionButton(
                      onPressed: () => context.push(Routes.addMyStory),
                      shape: const CircleBorder(),
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      child: Icon(
                        Icons.camera_alt_rounded,
                        size: Sizes.iconSize,
                      ),
                    ),
          body: NotificationListener<ScrollNotification>(
            onNotification: _handleArchivePullNotification,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(
                parent: ClampingScrollPhysics(),
              ),
              slivers: [
                SliverAppBar(
                  backgroundColor: ZenoraThemeColors.of(context).composerSurface,
                  expandedHeight:
                      selectionMode ||
                              _isForwardDestinationMode ||
                              widget.archivedOnly ||
                              !FeatureFlags.storiesEnabled
                          ? kToolbarHeight
                          : kIsWeb
                              ? 150
                              : constraints.maxWidth > 600
                                  ? 150
                                  : 140,
                  floating: false,
                  snap: false,
                  pinned: true,
                  automaticallyImplyLeading:
                      !selectionMode &&
                      (!widget.archivedOnly || _isForwardDestinationMode),
                  leading: selectionMode
                      ? IconButton(
                          tooltip: 'Cancel selection',
                          onPressed: _bulkActionInProgress ? null : _exitSelectionMode,
                          icon: Icon(Icons.close_rounded),
                        )
                      : _isForwardDestinationMode
                        ? IconButton(
                            tooltip: 'Cancel forwarding',
                            onPressed: () => context.pop(),
                            icon: Icon(Icons.arrow_back_rounded),
                          )
                        : widget.archivedOnly
                          ? IconButton(
                              tooltip: 'Back to chats',
                              onPressed: _bulkActionInProgress
                                  ? null
                                  : () => context.pop(),
                              icon: Icon(Icons.arrow_back_rounded),
                            )
                          : null,
                  title: selectionMode
                      ? Text(
                          '${selectedChats.length} selected',
                          style: TextStyle(
                            color: ZenoraThemeColors.of(context).composerText,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : _isForwardDestinationMode
                          ? Text(
                              'Forward to',
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).composerText,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : widget.archivedOnly
                          ? Text(
                              'Archived Chats',
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).composerText,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : !FeatureFlags.storiesEnabled
                              ? Text(
                                  'Zenora chat',
                                  style: TextStyle(
                                    color: ZenoraThemeColors.of(context).composerText,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                  ),
                                )
                              : ColapsedStories(
                                  resolver: _scrollListener,
                                  scrollController: _scrollController,
                                ),
                  flexibleSpace:
                      selectionMode ||
                              _isForwardDestinationMode ||
                              widget.archivedOnly ||
                              !FeatureFlags.storiesEnabled
                          ? null
                          : ExpandedStories(
                              resolver: _scrollListener,
                              scrollController: _scrollController,
                            ),
                  actions: selectionMode
                      ? [
                          IconButton(
                            tooltip: allSelectedPinned ? 'Unpin' : 'Pin',
                            onPressed: _bulkActionInProgress
                                ? null
                                : () => _runBulkAction(
                                      ChatBulkActionPlan.pinAction(selectedChats),
                                    ),
                            icon: Icon(allSelectedPinned
                                ? Icons.push_pin
                                : Icons.push_pin_outlined),
                          ),
                          IconButton(
                            tooltip: allSelectedMuted ? 'Unmute' : 'Mute',
                            onPressed: _bulkActionInProgress
                                ? null
                                : () => _runBulkAction(
                                      ChatBulkActionPlan.muteAction(selectedChats),
                                    ),
                            icon: Icon(allSelectedMuted
                                ? Icons.notifications_active_outlined
                                : Icons.notifications_off_outlined),
                          ),
                          IconButton(
                            tooltip: allSelectedArchived
                                ? 'Unarchive'
                                : 'Archive',
                            onPressed: _bulkActionInProgress ||
                                    (!allSelectedArchived && containsSavedMessages)
                                ? null
                                : () => _runBulkAction(
                                      allSelectedArchived
                                          ? 'unarchive'
                                          : 'archive',
                                    ),
                            icon: Icon(
                              allSelectedArchived
                                  ? Icons.unarchive_outlined
                                  : Icons.archive_outlined,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete / Leave',
                            onPressed: _bulkActionInProgress
                                ? null
                                : () => _confirmDelete(selectedChats),
                            icon: Icon(Icons.delete_outline, color: ZenoraThemeColors.of(context).error),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'More options',
                            onSelected: (value) {
                              if (value == 'select_all') {
                                _selectAllVisibleChats(visibleChats);
                              } else if (value == 'filter' && selectedChats.length == 1) {
                                _filterSelectedGroup(selectedChats.single);
                              }
                            },
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 'select_all',
                                child: Text('Select all chats'),
                              ),
                              if (isAdmin &&
                                  selectedChats.length == 1 &&
                                  selectedChats.single.type == ChatType.group)
                                PopupMenuItem(
                                  value: 'filter',
                                  child: Text(
                                    selectedChats.single.isFiltered
                                        ? 'Unfilter group'
                                        : 'Filter group',
                                  ),
                                ),
                            ],
                          ),
                        ]
                      : _isForwardDestinationMode
                          ? []
                          : [
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: IconButton(
                              key: ChatKeys.createChatButton,
                              onPressed: () => context.push(CreateChatScreen.route),
                              icon: Icon(Icons.search_rounded, size: Sizes.iconSize),
                            ),
                          ),
                        ],
                ),
                const SliverToBoxAdapter(child: CallOverlay()),
                ChatsList(
                  onChatSelected: _handleChatTap,
                  onChatLongPressed:
                      _isForwardDestinationMode ? null : _toggleChatSelection,
                  selectedChatIds: _selectedChatIds,
                  isSelectionMode: selectionMode || _isForwardDestinationMode,
                  isForwardDestinationMode: _isForwardDestinationMode,
                  excludedChatId: widget.excludedChatId,
                  isSavingPinnedChatOrder: _bulkActionInProgress,
                  pinnedChatOrderOverride: _pinnedChatOrderOverride,
                  onPinnedChatReorder: _handlePinnedChatsReordered,
                  isArchivedView: widget.archivedOnly,
                  archiveFolderHidden: _isForwardDestinationMode ? false : _archiveFolderHidden,
                  onArchiveFolderTap: _openArchivedChatsView,
                  onHideArchiveFolder: _isForwardDestinationMode ? null : () => _setArchiveFolderHidden(true),
                  archiveFolderRevealProgress: !_isForwardDestinationMode && _archiveFolderHidden
                      ? (_archivePullDistance / _archivePullRevealHeight)
                          .clamp(0.0, 1.0)
                      : 0.0,
                  archivePullSettling: !_isForwardDestinationMode && _archivePullSettling,
                  onChatArchiveRequested: _handleArchiveSwipe,
                ),
              ],
            ),
          ),
          ),
        );
      },
    );
  }
}

class _CapsuleActionButton extends StatelessWidget {
  const _CapsuleActionButton({
    required this.label,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: backgroundColor == ZenoraThemeColors.of(context).error
                  ? ZenoraThemeColors.of(context).error
                  : ZenoraThemeColors.of(context).divider,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: foregroundColor),
              SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: foregroundColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteCountRow extends StatelessWidget {
  const _DeleteCountRow({
    required this.icon,
    required this.label,
    required this.count,
  });

  final IconData icon;
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: ZenoraThemeColors.of(context).composerSecondaryText),
          SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: ZenoraThemeColors.of(context).composerText, fontSize: 13),
            ),
          ),
          Text(
            count.toString(),
            style: TextStyle(
              color: ZenoraThemeColors.of(context).composerText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
