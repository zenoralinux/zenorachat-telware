import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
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
import 'package:telware_cross_platform/features/stories/view_model/contact_view_model.dart';

class InboxScreen extends ConsumerStatefulWidget {
  static const String route = '/inbox-screen';
  final Function(ChatModel) onChatSelected;
  const InboxScreen({super.key, required this.onChatSelected});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  final ScrollController _scrollController = ScrollController();
  final Set<String> _selectedChatIds = <String>{};
  bool isAppBarCollapsed = false;
  bool _bulkActionInProgress = false;
  bool _isReorderingPinnedChats = false;
  List<String>? _pinnedChatOrderOverride;

  bool get _isSelectionMode => _selectedChatIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_scrollListener);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(chattingControllerProvider).init();
    });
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
    super.dispose();
  }

  Future<void> _refreshPage() async {
    await Future.wait<void>([
      ref.read(usersViewModelProvider.notifier).fetchContacts(),
      ref.read(chattingControllerProvider).getUserChats(),
    ]);
  }

  List<ChatModel> _selectedChats(Iterable<ChatModel> chats) =>
      chats.where((chat) => _selectedChatIds.contains(chat.id)).toList();

  void _toggleChatSelection(ChatModel chat) {
    final id = chat.id?.trim() ?? '';
    if (id.isEmpty) return;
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
      _showNotice('مالک گروه یا کانال نمی‌تواند گفتگو را ترک کند.', isError: true);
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
                      'حذف و ترک گفتگوهای انتخاب‌شده',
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
                '${deletable.length} گفتگو برای این عملیات انتخاب شده است.',
                style: const TextStyle(color: Palette.accentText),
              ),
              const SizedBox(height: 14),
              if (directMessageCount > 0)
                _DeleteCountRow(
                  icon: Icons.person_outline,
                  label: 'گفتگوی خصوصی',
                  count: directMessageCount,
                ),
              if (roomCount > 0)
                _DeleteCountRow(
                  icon: Icons.groups_2_outlined,
                  label: 'گروه و کانال؛ فقط ترک می‌شوند',
                  count: roomCount,
                ),
              if (savedCount > 0)
                _DeleteCountRow(
                  icon: Icons.bookmark_border,
                  label: 'پیام‌های ذخیره‌شده؛ پاک‌کردن تاریخچه',
                  count: savedCount,
                ),
              if (skippedOwners > 0) ...[
                const SizedBox(height: 8),
                Text(
                  '$skippedOwners گروه یا کانال متعلق به شما از عملیات ترک کنار گذاشته می‌شود.',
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
                                'حذف پیام‌ها برای هر دو طرف',
                                style: TextStyle(
                                  color: Palette.primaryText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'پیام‌های $directMessageCount گفتگوی خصوصی برای هر دو کاربر حذف می‌شوند.',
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
                    ? 'به‌صورت پیش‌فرض، گفتگوهای خصوصی فقط از حساب شما حذف می‌شوند. گروه‌ها و کانال‌ها فقط ترک می‌شوند.'
                    : 'گروه‌ها و کانال‌ها فقط ترک می‌شوند و پیام‌های آن‌ها حذف نمی‌شود.',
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
                      label: 'انصراف',
                      icon: Icons.close_rounded,
                      backgroundColor: Palette.trinary,
                      foregroundColor: Palette.primaryText,
                      onTap: () => Navigator.of(sheetContext).pop(false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CapsuleActionButton(
                      label: 'حذف / ترک',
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
                    'سقف سنجاق گفتگوها پر شده',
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
              'در فهرست اصلی حداکثر ۳ گفتگو را می‌توان سنجاق کرد. برای آزادکردن جایگاه، سنجاق یکی از گفتگوهای فعلی را بردارید.',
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
                  'گفتگوی سنجاق‌شده‌ای برای مدیریت پیدا نشد. فهرست را تازه‌سازی کنید و دوباره تلاش کنید.',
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
                                  'جایگاه ${index + 1}',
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
                                'برداشتن سنجاق',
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
                label: 'متوجه شدم',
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
      _showNotice('هیچ گفتگوی قابل انجامی در انتخاب فعلی وجود ندارد.',
          isError: true);
      return;
    }
    if (targets.length > 500) {
      _showNotice('در هر عملیات حداکثر ۵۰۰ گفتگو قابل پردازش است.',
          isError: true);
      return;
    }

    final roomIds = targets
        .map((chat) => int.tryParse(chat.id ?? '') ?? 0)
        .where((id) => id > 0)
        .toList(growable: false);
    if (roomIds.length != targets.length) {
      _showNotice('شناسه یکی از گفتگوهای انتخاب‌شده معتبر نیست.',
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
      final successText = switch (action) {
        'delete' => deleteDirectMessagesForBoth
            ? 'گفتگوها حذف شدند؛ پیام‌های خصوصی برای هر دو طرف پاک شدند.'
            : 'عملیات حذف و ترک گفتگوها انجام شد.',
        'pin' => 'گفتگوهای انتخاب‌شده سنجاق شدند.',
        'unpin' => 'سنجاق گفتگوهای انتخاب‌شده برداشته شد.',
        'mute' => 'اعلان گفتگوهای انتخاب‌شده بی‌صدا شد.',
        'unmute' => 'اعلان گفتگوهای انتخاب‌شده فعال شد.',
        _ => 'عملیات انجام شد.',
      };
      _showNotice(successText);
    } catch (error) {
      if (!mounted) return;
      if (action == 'pin' && error.toString().contains('PIN_LIMIT_REACHED')) {
        setState(() => _bulkActionInProgress = false);
        await _showPinLimitDialog();
      } else if (error.toString().contains('ROOM_OWNER_CANNOT_LEAVE')) {
        _showNotice('مالک گروه یا کانال نمی‌تواند آن را ترک کند.',
            isError: true);
      } else {
        _showNotice('عملیات گفتگوها انجام نشد: $error', isError: true);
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

  void _enterPinnedChatReorderMode() {
    if (_isSelectionMode || _bulkActionInProgress) return;
    if (_currentPinnedChatsInVisualOrder().length < 2) {
      _showNotice('برای تغییر ترتیب، حداقل دو گفتگوی سنجاق‌شده لازم است.');
      return;
    }
    setState(() {
      _isReorderingPinnedChats = true;
      _pinnedChatOrderOverride = null;
    });
    HapticFeedback.selectionClick();
  }

  void _exitPinnedChatReorderMode() {
    if (!_isReorderingPinnedChats || _bulkActionInProgress) return;
    setState(() {
      _isReorderingPinnedChats = false;
      _pinnedChatOrderOverride = null;
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _handlePinnedChatsReordered(
    int oldIndex,
    int newIndex,
  ) async {
    if (!_isReorderingPinnedChats || _bulkActionInProgress) return;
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
      _showNotice('ترتیب گفتگوهای سنجاق‌شده ذخیره شد.');
    } catch (error) {
      await ref.read(chattingControllerProvider).getUserChats(forceRefresh: true);
      if (!mounted) return;
      setState(() {
        _pinnedChatOrderOverride = null;
        _bulkActionInProgress = false;
      });
      _showNotice('ذخیره ترتیب گفتگوها ناموفق بود: $error', isError: true);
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
    final selectedChats = _selectedChats(chats);
    final selectionMode = _isSelectionMode;
    final pinReorderMode = _isReorderingPinnedChats;
    final pinnedChats = _currentPinnedChatsInVisualOrder();
    final isAdmin = ref.watch(userProvider)?.isAdmin == true;
    final allSelectedPinned = selectedChats.isNotEmpty &&
        selectedChats.every((chat) => chat.isPinned);
    final allSelectedMuted = selectedChats.isNotEmpty &&
        selectedChats.every((chat) => chat.isMuted);

    return LayoutBuilder(
      builder: (context, constraints) {
        return PopScope<void>(
          canPop: !selectionMode && !_isReorderingPinnedChats,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && selectionMode) {
              _exitSelectionMode();
            } else if (!didPop && _isReorderingPinnedChats) {
              _exitPinnedChatReorderMode();
            }
          },
          child: Scaffold(
            drawer: const AppDrawer(),
          floatingActionButton: kIsWeb || selectionMode || pinReorderMode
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
          body: RefreshIndicator(
            onRefresh: _refreshPage,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  backgroundColor: Palette.secondary,
                  expandedHeight: (selectionMode || pinReorderMode)
                      ? kToolbarHeight
                      : kIsWeb
                          ? 150
                          : constraints.maxWidth > 600
                              ? 150
                              : 140,
                  floating: false,
                  snap: false,
                  pinned: true,
                  automaticallyImplyLeading: !selectionMode && !pinReorderMode,
                  leading: selectionMode || pinReorderMode
                      ? IconButton(
                          tooltip: selectionMode ? 'لغو انتخاب' : 'پایان تغییر ترتیب',
                          onPressed: selectionMode
                              ? _exitSelectionMode
                              : _exitPinnedChatReorderMode,
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null,
                  title: selectionMode
                      ? Text(
                          '${selectedChats.length} گفتگو انتخاب شده',
                          style: const TextStyle(
                            color: Palette.primaryText,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : pinReorderMode
                          ? const Text(
                              'ترتیب گفتگوهای سنجاق‌شده',
                              style: TextStyle(
                                color: Palette.primaryText,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : ColapsedStories(
                              resolver: _scrollListener,
                              scrollController: _scrollController,
                            ),
                  flexibleSpace: (selectionMode || pinReorderMode)
                      ? null
                      : ExpandedStories(
                          resolver: _scrollListener,
                          scrollController: _scrollController,
                        ),
                  actions: selectionMode
                      ? [
                          IconButton(
                            tooltip: allSelectedPinned
                                ? 'برداشتن سنجاق'
                                : 'سنجاق',
                            onPressed: _bulkActionInProgress
                                ? null
                                : () => _runBulkAction(
                                      ChatBulkActionPlan.pinAction(selectedChats),
                                    ),
                            icon: Icon(
                              allSelectedPinned
                                  ? Icons.push_pin
                                  : Icons.push_pin_outlined,
                            ),
                          ),
                          IconButton(
                            tooltip: allSelectedMuted ? 'با صدا' : 'بی‌صدا',
                            onPressed: _bulkActionInProgress
                                ? null
                                : () => _runBulkAction(
                                      ChatBulkActionPlan.muteAction(selectedChats),
                                    ),
                            icon: Icon(
                              allSelectedMuted
                                  ? Icons.notifications_active_outlined
                                  : Icons.notifications_off_outlined,
                            ),
                          ),
                          IconButton(
                            tooltip: 'حذف / ترک',
                            onPressed: _bulkActionInProgress
                                ? null
                                : () => _confirmDelete(selectedChats),
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Palette.error,
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'گزینه‌های بیشتر',
                            onSelected: (value) {
                              if (value == 'select_all') {
                                _selectAllVisibleChats(chats);
                              } else if (value == 'filter' &&
                                  selectedChats.length == 1) {
                                _filterSelectedGroup(selectedChats.single);
                              }
                            },
                            itemBuilder: (context) => [
                              const PopupMenuItem(
                                value: 'select_all',
                                child: Text('انتخاب همه گفتگوها'),
                              ),
                              if (isAdmin &&
                                  selectedChats.length == 1 &&
                                  selectedChats.single.type == ChatType.group)
                                PopupMenuItem(
                                  value: 'filter',
                                  child: Text(
                                    selectedChats.single.isFiltered
                                        ? 'خارج‌کردن از فیلتر'
                                        : 'فیلترکردن گروه',
                                  ),
                                ),
                            ],
                          ),
                        ]
                      : pinReorderMode
                          ? [
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 12),
                                child: TextButton(
                                  onPressed: _bulkActionInProgress
                                      ? null
                                      : _exitPinnedChatReorderMode,
                                  child: Text(
                                    _bulkActionInProgress ? 'ذخیره...' : 'تمام',
                                    style: const TextStyle(
                                      color: Palette.accent,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ]
                          : [
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: IconButton(
                                  key: ChatKeys.createChatButton,
                                  onPressed: () => context.push(CreateChatScreen.route),
                                  icon: const Icon(
                                    Icons.search_rounded,
                                    size: Sizes.iconSize,
                                  ),
                                ),
                              ),
                              if (pinnedChats.length > 1)
                                PopupMenuButton<String>(
                                  tooltip: 'گزینه‌های گفتگو',
                                  onSelected: (value) {
                                    if (value == 'reorder_pinned') {
                                      _enterPinnedChatReorderMode();
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    const PopupMenuItem(
                                      value: 'reorder_pinned',
                                      child: Row(
                                        children: [
                                          Icon(Icons.drag_handle_rounded, size: 19),
                                          SizedBox(width: 10),
                                          Text('تغییر ترتیب گفتگوهای سنجاق‌شده'),
                                        ],
                                      ),
                                    ),
                                  ],
                              ),
                            ],
                ),
                const SliverToBoxAdapter(child: CallOverlay()),
                if (pinReorderMode)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: Palette.accent.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: Palette.accent.withOpacity(0.20),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.drag_indicator_rounded,
                                color: Palette.accent, size: 19),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                _bulkActionInProgress
                                    ? 'در حال ذخیره ترتیب جدید...'
                                    : 'گفتگوها را نگه دارید و به جایگاه دلخواه بکشید.',
                                style: const TextStyle(
                                  color: Palette.primaryText,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            if (_bulkActionInProgress)
                              const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Palette.accent,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ChatsList(
                  onChatSelected: _handleChatTap,
                  onChatLongPressed: _toggleChatSelection,
                  selectedChatIds: _selectedChatIds,
                  isSelectionMode: selectionMode,
                  isPinReorderMode: pinReorderMode,
                  pinnedChatOrderOverride: _pinnedChatOrderOverride,
                  onPinnedChatReorder: _handlePinnedChatsReordered,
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
