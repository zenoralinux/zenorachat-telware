import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_bulk_action_plan.dart';
import 'package:telware_cross_platform/features/chat/utils/pinned_chat_order.dart';
import 'package:telware_cross_platform/features/chat/view/screens/create_chat_screen.dart';
import 'package:telware_cross_platform/features/chat/view/widget/call_overlay_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/home/view/widget/colapsed_expaned_stories.dart';
import 'package:telware_cross_platform/features/home/view/widget/drawer.dart';
import 'package:telware_cross_platform/features/stories/view/widget/chats_list.dart';

class InboxScreen extends ConsumerStatefulWidget {
  static const String route = '/inbox-screen';
  final Function(ChatModel) onChatSelected;
  const InboxScreen({super.key, required this.onChatSelected});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> with TickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final ScrollController _archiveScrollController = ScrollController();
  late final AnimationController _archivePageController;
  final Set<String> _selectedChatIds = <String>{};
  bool isAppBarCollapsed = false;
  bool _bulkActionInProgress = false;
  List<String>? _pinnedChatOrderOverride;
  bool _archivedChatsView = false;
  bool _archiveFolderHidden = false;
  String? _archiveVisibilityUserId;
  String? _archiveVisibilityLoadingUserId;
  int _archiveVisibilityRequest = 0;
  int? _archiveBackPointerId;
  Offset? _archiveBackStartPosition;
  Offset? _archiveBackLastPosition;
  Duration? _archiveBackLastTimestamp;
  double _archiveBackDistance = 0;
  double _archiveBackVelocity = 0;
  double _archivePullProgress = 0;
  DateTime? _archivePullStartedAt;

  bool get _isSelectionMode => _selectedChatIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _archivePageController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 190),
      value: 0,
    );
    _scrollController.addListener(_scrollListener);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(chattingControllerProvider).init();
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

  Future<void> _setArchiveFolderHidden(bool hidden) async {
    if (_archiveFolderHidden == hidden) return;
    setState(() => _archiveFolderHidden = hidden);
    HapticFeedback.selectionClick();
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

  void _openArchivedChatsView() {
    if (_archivedChatsView || _bulkActionInProgress) return;
    if (_archiveScrollController.hasClients) {
      _archiveScrollController.jumpTo(0);
    }
    setState(() => _archivedChatsView = true);
    HapticFeedback.selectionClick();
    _archivePageController.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_archiveScrollController.hasClients) {
        _archiveScrollController.jumpTo(0);
      }
    });
  }

  Future<void> _closeArchivedChatsView() async {
    if (!_archivedChatsView || _bulkActionInProgress) return;
    HapticFeedback.selectionClick();
    await _archivePageController.reverse();
    if (!mounted) return;
    setState(() {
      _archivedChatsView = false;
      _selectedChatIds.clear();
    });
  }

  bool get _canRevealArchiveFolder =>
      !_archivedChatsView &&
      _archiveFolderHidden &&
      !_isSelectionMode &&
      !_bulkActionInProgress;

  void _handleArchiveBackPointerDown(PointerDownEvent event) {
    if (!_archivedChatsView ||
        _isSelectionMode ||
        _bulkActionInProgress ||
        _archivePageController.value < .99) {
      return;
    }
    final width = MediaQuery.sizeOf(context).width;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final x = event.localPosition.dx;
    final isLeadingEdge = isRtl ? x >= width - 28 : x <= 28;
    if (!isLeadingEdge) return;

    _archivePageController.stop(canceled: false);
    _archiveBackPointerId = event.pointer;
    _archiveBackStartPosition = event.localPosition;
    _archiveBackLastPosition = event.localPosition;
    _archiveBackLastTimestamp = event.timeStamp;
    _archiveBackDistance = 0;
    _archiveBackVelocity = 0;
  }

  void _handleArchiveBackPointerMove(PointerMoveEvent event) {
    if (_archiveBackPointerId != event.pointer ||
        _archiveBackStartPosition == null ||
        _archiveBackLastPosition == null ||
        _archiveBackLastTimestamp == null) {
      return;
    }

    final start = _archiveBackStartPosition!;
    final last = _archiveBackLastPosition!;
    final delta = event.localPosition - last;
    final movedFromStart = event.localPosition - start;
    if (_archiveBackDistance < 12 &&
        movedFromStart.dy.abs() > 12 &&
        movedFromStart.dy.abs() > movedFromStart.dx.abs()) {
      _handleArchiveBackPointerCancel();
      return;
    }

    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final closingDelta = isRtl ? -delta.dx : delta.dx;
    final elapsedMicros =
        event.timeStamp.inMicroseconds - _archiveBackLastTimestamp!.inMicroseconds;
    if (elapsedMicros > 0) {
      _archiveBackVelocity = closingDelta * 1000000 / elapsedMicros;
    }
    final width = MediaQuery.sizeOf(context).width;
    _archiveBackDistance = (isRtl
            ? start.dx - event.localPosition.dx
            : event.localPosition.dx - start.dx)
        .clamp(0.0, width)
        .toDouble();
    _archivePageController.value =
        (1 - _archiveBackDistance / width).clamp(0.0, 1.0).toDouble();
    _archiveBackLastPosition = event.localPosition;
    _archiveBackLastTimestamp = event.timeStamp;
  }

  void _handleArchiveBackPointerUp(PointerEvent event) {
    if (_archiveBackPointerId != event.pointer) return;
    final width = MediaQuery.sizeOf(context).width;
    final shouldClose = _archiveBackDistance >= width * .33 ||
        _archiveBackVelocity >= 1400;
    _resetArchiveBackPointer();
    if (!mounted || !_archivedChatsView) return;
    if (shouldClose) {
      _closeArchivedChatsView();
    } else {
      _archivePageController.forward();
    }
  }

  void _handleArchiveBackPointerCancel() {
    final wasTracking = _archiveBackPointerId != null;
    _resetArchiveBackPointer();
    if (wasTracking && mounted && _archivedChatsView) {
      _archivePageController.forward();
    }
  }

  void _resetArchiveBackPointer() {
    _archiveBackPointerId = null;
    _archiveBackStartPosition = null;
    _archiveBackLastPosition = null;
    _archiveBackLastTimestamp = null;
    _archiveBackDistance = 0;
    _archiveBackVelocity = 0;
  }

  bool _handleArchivePullNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (!_canRevealArchiveFolder) {
      if (_archivePullProgress > 0 || _archivePullStartedAt != null) {
        setState(() {
          _archivePullProgress = 0;
          _archivePullStartedAt = null;
        });
      }
      return false;
    }

    if (notification is OverscrollNotification) {
      final atTop = notification.metrics.pixels <=
          notification.metrics.minScrollExtent + 1;
      if (atTop && notification.overscroll < 0) {
        _archivePullStartedAt ??= DateTime.now();
        setState(() {
          _archivePullProgress = (_archivePullProgress +
                  (-notification.overscroll / 150))
              .clamp(0.0, 1.15)
              .toDouble();
        });
      } else if (notification.overscroll > 0 &&
          _archivePullProgress > 0) {
        setState(() {
          _archivePullProgress = (_archivePullProgress -
                  notification.overscroll / 150)
              .clamp(0.0, 1.15)
              .toDouble();
          if (_archivePullProgress < .02) {
            _archivePullStartedAt = null;
          }
        });
      }
    } else if (notification is ScrollEndNotification &&
        _archivePullStartedAt != null) {
      final elapsed = DateTime.now().difference(_archivePullStartedAt!);
      final shouldReveal = _archivePullProgress >= .85 &&
          elapsed >= const Duration(milliseconds: 200);
      setState(() {
        _archivePullProgress = 0;
        _archivePullStartedAt = null;
      });
      if (shouldReveal) {
        HapticFeedback.mediumImpact();
        _setArchiveFolderHidden(false);
      }
    }
    return false;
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

  @override
  void dispose() {
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    _archiveScrollController.dispose();
    _archivePageController.dispose();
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
          backgroundColor: isError ? Palette.error : Palette.trinary,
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
      backgroundColor: Palette.secondary,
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
                    color: Palette.accentText.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Icon(Icons.delete_outline, color: Palette.error, size: 26),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Delete / leave selected chats',
                      style: TextStyle(
                        color: Palette.primaryText,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${deletable.length} chat(s) selected for this action.',
                style: const TextStyle(color: Palette.accentText),
              ),
              const SizedBox(height: 14),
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
                const SizedBox(height: 8),
                Text(
                  '$skippedOwners owned group(s) or channel(s) will be skipped.',
                  style: const TextStyle(color: Palette.deactivated, fontSize: 12),
                ),
              ],
              if (directMessageCount > 0) ...[
                const Divider(height: 24, color: Palette.quaternary),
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
                                ? Palette.accent
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: deleteDirectMessagesForBoth
                                  ? Palette.accent
                                  : Palette.accentText,
                              width: 1.4,
                            ),
                          ),
                          child: deleteDirectMessagesForBoth
                              ? const Icon(Icons.check_rounded,
                                  size: 15, color: Colors.white)
                              : null,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Delete messages for both participants',
                                style: TextStyle(
                                  color: Palette.primaryText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Messages in $directMessageCount private chat(s) will be deleted for both participants.',
                                style: const TextStyle(
                                  color: Palette.accentText,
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
              const SizedBox(height: 6),
              Text(
                directMessageCount > 0
                    ? 'By default, private chats are deleted only from your account. Groups and channels are only left.'
                    : 'Groups and channels are only left; their messages are not deleted.',
                style: const TextStyle(
                  color: Palette.accentText,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _CapsuleActionButton(
                      label: 'Cancel',
                      icon: Icons.close_rounded,
                      backgroundColor: Palette.trinary,
                      foregroundColor: Palette.primaryText,
                      onTap: () => Navigator.of(sheetContext).pop(false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CapsuleActionButton(
                      label: 'Delete / Leave',
                      icon: Icons.delete_outline_rounded,
                      backgroundColor: Palette.error,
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
          color: Palette.secondary,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(color: Palette.quaternary.withOpacity(0.9)),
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
                  color: Palette.accentText.withOpacity(0.55),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Palette.accent.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.push_pin_rounded,
                      color: Palette.accent, size: 21),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Pin limit reached',
                    style: TextStyle(
                      color: Palette.primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'You can pin up to 3 chats in the main list. Unpin an existing chat to make room.',
              style: TextStyle(
                color: Palette.accentText,
                height: 1.5,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 14),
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
                          ? Palette.accent
                          : Palette.quaternary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 13),
            if (pinnedChats.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'No pinned chats were found. Refresh the list and try again.',
                  style: TextStyle(color: Palette.accentText, fontSize: 13),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: pinnedChats.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: Palette.quaternary),
                  itemBuilder: (context, index) {
                    final chat = pinnedChats[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: Palette.trinary,
                            child: Text(
                              chat.title.trim().isEmpty
                                  ? '?'
                                  : chat.title.trim().characters.first,
                              style: const TextStyle(
                                color: Palette.primaryText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  chat.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Palette.primaryText,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Position ${index + 1}',
                                  style: const TextStyle(
                                    color: Palette.accentText,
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
                                color: Palette.trinary,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: Palette.quaternary),
                              ),
                              child: const Text(
                                'Unpin',
                                style: TextStyle(
                                  color: Palette.accent,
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
            const SizedBox(height: 15),
            SizedBox(
              width: double.infinity,
              child: _CapsuleActionButton(
                label: 'Got it',
                icon: Icons.check_rounded,
                backgroundColor: Palette.trinary,
                foregroundColor: Palette.primaryText,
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

  Widget _buildArchiveAwareScrollView({
    required BuildContext context,
    required BoxConstraints constraints,
    required bool archivedView,
    required bool selectionMode,
    required List<ChatModel> selectedChats,
    required bool allSelectedPinned,
    required bool allSelectedMuted,
    required bool allSelectedArchived,
    required bool containsSavedMessages,
    required bool isAdmin,
    required List<ChatModel> visibleChats,
    required ScrollController controller,
  }) {
    return CustomScrollView(
      key: ValueKey<String>(archivedView ? 'archive' : 'inbox'),
      controller: controller,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  backgroundColor: Palette.secondary,
                  expandedHeight: selectionMode || archivedView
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
                      !selectionMode && !archivedView,
                  leading: selectionMode
                      ? IconButton(
                          tooltip: 'Cancel selection',
                          onPressed: _bulkActionInProgress ? null : _exitSelectionMode,
                          icon: const Icon(Icons.close_rounded),
                        )
                      : archivedView
                          ? IconButton(
                              tooltip: 'Back to chats',
                              onPressed: _bulkActionInProgress
                                  ? null
                                  : _closeArchivedChatsView,
                              icon: const Icon(Icons.arrow_back_rounded),
                            )
                          : null,
                  title: selectionMode
                      ? Text(
                          '${selectedChats.length} selected',
                          style: const TextStyle(
                            color: Palette.primaryText,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : archivedView
                          ? const Text(
                              'Archived Chats',
                              style: TextStyle(
                                color: Palette.primaryText,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : ColapsedStories(
                              resolver: _scrollListener,
                              scrollController: _scrollController,
                            ),
                  flexibleSpace: selectionMode || archivedView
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
                            icon: const Icon(Icons.delete_outline, color: Palette.error),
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
                              const PopupMenuItem(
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
                      : [
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: IconButton(
                              key: ChatKeys.createChatButton,
                              onPressed: () => context.push(CreateChatScreen.route),
                              icon: const Icon(Icons.search_rounded, size: Sizes.iconSize),
                            ),
                          ),
                        ],
                ),
                SliverToBoxAdapter(
                  child: archivedView
                      ? const SizedBox.shrink()
                      : const CallOverlay(),
                ),
                ChatsList(
                  onChatSelected: _handleChatTap,
                  onChatLongPressed: _toggleChatSelection,
                  selectedChatIds: _selectedChatIds,
                  isSelectionMode: selectionMode,
                  isSavingPinnedChatOrder: _bulkActionInProgress,
                  pinnedChatOrderOverride: _pinnedChatOrderOverride,
                  onPinnedChatReorder: _handlePinnedChatsReordered,
                  isArchivedView: archivedView,
                  archiveFolderHidden: _archiveFolderHidden,
                  onArchiveFolderTap: _openArchivedChatsView,
                  onHideArchiveFolder: () => _setArchiveFolderHidden(true),
                  onChatArchiveRequested: _handleArchiveSwipe,
                ),
              ],
            );
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsViewModelProvider);
    final currentUserId = ref.watch(userProvider)?.id?.trim() ?? '';
    if (_archiveVisibilityUserId != currentUserId &&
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
        .where((chat) => chat.isArchived == _archivedChatsView)
        .toList(growable: false);
    final mainVisibleChats = chats
        .where((chat) => !chat.isArchived)
        .toList(growable: false);
    final archivedVisibleChats = chats
        .where((chat) => chat.isArchived)
        .toList(growable: false);
    final transitionDirection =
        Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        return PopScope<void>(
          canPop: !selectionMode && !_archivedChatsView,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !_bulkActionInProgress) {
              if (selectionMode) {
                _exitSelectionMode();
              } else if (_archivedChatsView) {
                _closeArchivedChatsView();
              }
            }
          },
          child: Scaffold(
            drawer: const AppDrawer(),
            drawerEnableOpenDragGesture: !_archivedChatsView,
          floatingActionButton: kIsWeb || selectionMode || _archivedChatsView
              ? const SizedBox()
              : FloatingActionButton(
                  onPressed: () => context.push(Routes.addMyStory),
                  shape: const CircleBorder(),
                  backgroundColor: Palette.accent,
                  child: const Icon(
                    Icons.camera_alt_rounded,
                    size: Sizes.iconSize,
                  ),
                ),
          body: Listener(
            onPointerDown: _handleArchiveBackPointerDown,
            onPointerMove: _handleArchiveBackPointerMove,
            onPointerUp: _handleArchiveBackPointerUp,
            onPointerCancel: (_) => _handleArchiveBackPointerCancel(),
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.hardEdge,
              children: [
                AnimatedBuilder(
                  animation: _archivePageController,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleArchivePullNotification,
                    child: _buildArchiveAwareScrollView(
                      context: context,
                      constraints: constraints,
                      archivedView: false,
                      selectionMode: selectionMode,
                      selectedChats: selectedChats,
                      allSelectedPinned: allSelectedPinned,
                      allSelectedMuted: allSelectedMuted,
                      allSelectedArchived: allSelectedArchived,
                      containsSavedMessages: containsSavedMessages,
                      isAdmin: isAdmin,
                      visibleChats: mainVisibleChats,
                      controller: _scrollController,
                    ),
                  ),
                  builder: (context, child) {
                    final progress = _archivePageController.value;
                    return Transform.translate(
                      offset: Offset(-constraints.maxWidth * .22 * progress * transitionDirection, 0),
                      child: Opacity(
                        opacity: 1 - (.18 * progress),
                        child: IgnorePointer(
                          ignoring: _archivedChatsView,
                          child: child,
                        ),
                      ),
                    );
                  },
                ),
                AnimatedBuilder(
                  animation: _archivePageController,
                  child: _buildArchiveAwareScrollView(
                    context: context,
                    constraints: constraints,
                    archivedView: true,
                    selectionMode: selectionMode,
                    selectedChats: selectedChats,
                    allSelectedPinned: allSelectedPinned,
                    allSelectedMuted: allSelectedMuted,
                    allSelectedArchived: allSelectedArchived,
                    containsSavedMessages: containsSavedMessages,
                    isAdmin: isAdmin,
                    visibleChats: archivedVisibleChats,
                    controller: _archiveScrollController,
                  ),
                  builder: (context, child) {
                    final progress = _archivePageController.value;
                    return Transform.translate(
                      offset: Offset(constraints.maxWidth * (1 - progress) * transitionDirection, 0),
                      child: Opacity(
                        opacity: progress,
                        child: IgnorePointer(
                          ignoring: !_archivedChatsView,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(.14 * progress),
                                  blurRadius: 18,
                                  offset: const Offset(-6, 0),
                                ),
                              ],
                            ),
                            child: child,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (_archivePullProgress > 0)
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 76,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Palette.secondary,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Palette.quaternary),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(.10),
                                blurRadius: 16,
                                offset: const Offset(0, 5),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Transform.rotate(
                                angle: _archivePullProgress * 3.141592653589793,
                                child: const Icon(
                                  Icons.keyboard_double_arrow_down_rounded,
                                  size: 20,
                                  color: Palette.accent,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _archivePullProgress >= .85
                                    ? 'Release to show Archive'
                                    : 'Pull to show Archive',
                                style: const TextStyle(
                                  color: Palette.primaryText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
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
              color: backgroundColor == Palette.error
                  ? Palette.error
                  : Palette.quaternary,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: foregroundColor),
              const SizedBox(width: 7),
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
          Icon(icon, size: 18, color: Palette.accentText),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Palette.primaryText, fontSize: 13),
            ),
          ),
          Text(
            count.toString(),
            style: const TextStyle(
              color: Palette.primaryText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
