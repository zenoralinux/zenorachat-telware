import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
import 'package:telware_cross_platform/features/auth/view/widget/confirmation_dialog.dart';
import 'package:telware_cross_platform/features/auth/view/widget/title_element.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/call_overlay_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/models/search_recent_entry.dart';
import 'package:telware_cross_platform/features/chat/services/local_search_recents_store.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/home/models/home_state.dart';
import 'package:telware_cross_platform/features/home/repository/home_remote_repository.dart';
import 'package:telware_cross_platform/features/home/view_model/home_view_model.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/user_chats.dart';
import 'package:telware_cross_platform/features/user/view_model/user_view_model.dart';

class CreateChatScreen extends ConsumerStatefulWidget {
  static const String route = '/create-chat';
  final List<MessageModel>? forwardedMessages;

  const CreateChatScreen({super.key, this.forwardedMessages = const []});

  @override
  ConsumerState<CreateChatScreen> createState() => _CreateChatScreen();
}

class _CreateChatScreen extends ConsumerState<CreateChatScreen>
    with TickerProviderStateMixin {
  late List<Map<String, dynamic>> fullUserChats;
  late List<Map<String, dynamic>> userChats;
  List<ChatModel> globalSearchResults = [];
  List<ChatModel> groupsGlobalSearchResults = [];
  List<UserModel> usersGlobalSearchResults = [];
  List<ChatModel> channelsGlobalSearchResults = [];
  List<ChatModel> localSearchResultsChats = [];
  List<MessageModel> localSearchResultsMessages = [];
  List<List<MapEntry<int, int>>> localSearchResultsChatTitleMatches = [];
  List<List<MapEntry<int, int>>> localSearchResultsChatMessagesMatches = [];
  List<ChatModel> remoteSearchResults = [];
  late TabController _tabController;
  late List<ScrollController> _tabScrollControllers;
  late List<VoidCallback> _tabScrollListeners;
  final TextEditingController searchController = TextEditingController();
  Timer? _searchDebounce;
  String _lastSearchQuery = '';
  late int tabsLength;
  late List<Tab> tabs;
  late bool isAdmin;

  Future<List<UserModel>> _usersFuture = Future.value(<UserModel>[]);
  bool _isUserContentSet = false;
  late final LocalSearchRecentsStore? _recentStore;
  List<SearchRecentEntry> _recentSearches = const <SearchRecentEntry>[];

  @override
  void initState() {
    super.initState();
    isAdmin = ref.read(userProvider)!.isAdmin;
    _recentStore = LocalSearchRecentsStore.tryCreate(
      scopeId: ref.read(userProvider)?.id ?? '',
    );
    _recentSearches = _recentStore?.read() ?? const <SearchRecentEntry>[];
    // Search has the same six tabs for every account role. People are shown
    // inside Chats results so selecting one can start a direct conversation.
    tabsLength = 6;
    tabs = [
      const Tab(text: 'Chats'),
      const Tab(text: 'Channels'),
      const Tab(text: 'Media'),
      const Tab(text: 'Files'),
      const Tab(text: 'Music'),
      const Tab(text: 'Voice'),
    ];
    _tabController = TabController(vsync: this, length: tabsLength);
    _tabController.addListener(_onSearchTabChanged);

    // TabBarView may keep the active page and its neighbours mounted at the
    // same time. A ScrollController must never be attached to more than one
    // scrollable, so every search tab owns a controller and pagination
    // listener of its own.
    _tabScrollControllers = List<ScrollController>.generate(
      tabsLength,
      (_) => ScrollController(),
      growable: false,
    );
    _tabScrollListeners = _tabScrollControllers
        .map((controller) => () => _onSearchScroll(controller))
        .toList(growable: false);
    for (var index = 0; index < _tabScrollControllers.length; index++) {
      _tabScrollControllers[index].addListener(_tabScrollListeners[index]);
    }
    fullUserChats = <Map<String, dynamic>>[
      {"options": <Map<String, dynamic>>[]}
    ];
    userChats = fullUserChats;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _tabController.removeListener(_onSearchTabChanged);
    for (var index = 0; index < _tabScrollControllers.length; index++) {
      _tabScrollControllers[index]
        ..removeListener(_tabScrollListeners[index])
        ..dispose();
    }
    _tabController.dispose();
    searchController.dispose();
    super.dispose();
  }


  void _onSearchScroll(ScrollController controller) {
    if (!controller.hasClients || searchController.text.trim().isEmpty) return;

    // Only the visible tab should request another page. Each controller has
    // exactly one attached scroll position, avoiding the multi-position
    // assertion that can blank the whole TabBarView.
    final activeIndex = _tabController.index;
    if (activeIndex < 0 ||
        activeIndex >= _tabScrollControllers.length ||
        !identical(controller, _tabScrollControllers[activeIndex])) {
      return;
    }

    if (controller.position.extentAfter < 360) {
      ref.read(homeViewModelProvider.notifier).loadMoreSearchResults();
    }
  }

  void _onSearchTabChanged() {
    if (!_tabController.indexIsChanging && searchController.text.trim().isNotEmpty) {
      _lastSearchQuery = '';
      _scheduleSearch(searchController.text);
    }
  }

  void _scheduleSearch(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      _lastSearchQuery = '';
      ref.read(homeViewModelProvider.notifier).fetchSearchResults('', <String>[], 'text', true);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 260), () {
      if (!mounted || query == _lastSearchQuery) return;
      _lastSearchQuery = query;
      filterView(query);
    });
  }

  Future<void> _createNewChat(UserModel userInfo) async {
    final myUser = ref.read(userProvider);
    final currentUserId = myUser?.id ?? '';
    final otherUserId = userInfo.id ?? '';
    if (currentUserId.isEmpty || otherUserId.isEmpty) return;

    final displayName =
        '${userInfo.screenFirstName} ${userInfo.screenLastName}'.trim();
    await _recordRecent(
      SearchRecentEntry.user(
        id: otherUserId,
        title: displayName.isNotEmpty
            ? displayName
            : (userInfo.username.isNotEmpty ? userInfo.username : 'User'),
        username: userInfo.username,
        firstName: userInfo.screenFirstName,
        lastName: userInfo.screenLastName,
        photo: userInfo.photo,
      ),
    );
    if (!mounted) return;

    try {
      // dm_open.php creates the DM pair when needed and also unhides an
      // existing conversation for this account.
      final openedChat = await ref
          .read(homeRemoteRepositoryProvider)
          .openDirectChat(
            currentUserId: currentUserId,
            otherUser: userInfo,
          );
      if (!mounted) return;

      final chats = ref.read(chatsViewModelProvider.notifier);
      final cachedChat = chats.getChatById(openedChat.id ?? '');
      final chat = cachedChat ?? openedChat;
      if (cachedChat == null) {
        chats.addChat(openedChat);
      }

      context.pushReplacement(
        Routes.chatScreen,
        extra: [chat, widget.forwardedMessages],
      );
    } catch (error) {
      debugPrint('Could not open direct conversation: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('شروع گفتگوی جدید ناموفق بود')),
      );
    }
  }

  Widget sectionName(String name) {
    final dynamic section = {
      "trailingFontSize": 13.0,
      "padding": const EdgeInsets.fromLTRB(25, 12, 9, 7),
      "lineHeight": 1.2,
      "options": <Map<String, dynamic>>[],
      "trailingColor": Palette.background,
      "trailing": name,
    };
    final title = section["title"] ?? "";
    final trailingFontSize = section["trailingFontSize"];
    final lineHeight = section["lineHeight"];
    final padding = section["padding"];
    final options = section["options"];
    final trailing = section["trailing"] ?? "";
    final titleFontSize = section["titleFontSize"];
    final trailingColor = section["trailingColor"];
    return SettingsSection(
      title: title,
      titleFontSize: titleFontSize,
      padding: padding,
      trailingFontSize: trailingFontSize,
      trailingLineHeight: lineHeight,
      settingsOptions: options,
      trailing: trailing,
      trailingColor: trailingColor,
    );
  }

  Future<void> _recordRecent(SearchRecentEntry entry) async {
    final store = _recentStore;
    if (store == null) return;

    try {
      final updated = await store.record(entry);
      if (!mounted) return;
      setState(() => _recentSearches = updated);
    } catch (error) {
      // Local search history is optional and must never block opening a result.
      debugPrint('Could not save local search recent: $error');
    }
  }

  String _recentSearchSubtitle(SearchRecentEntry entry) {
    if (entry.kind == 'user') {
      final username = entry.username?.trim() ?? '';
      return username.isEmpty
          ? 'Person'
          : '@${username.startsWith('@') ? username.substring(1) : username}';
    }

    switch (entry.roomType) {
      case 'channel':
        return 'Channel';
      case 'group':
        return 'Group';
      default:
        return entry.messageId == null ? 'Chat' : 'Message';
    }
  }

  Widget _buildRecentSearches() {
    return SingleChildScrollView(
      controller: _tabScrollControllers[0],
      child: Column(
        children: [
          sectionName('Recent searches'),
          ..._recentSearches.map(_buildRecentSearchRow),
        ],
      ),
    );
  }

  Widget _buildRecentSearchRow(SearchRecentEntry entry) {
    return Material(
      color: Palette.secondary,
      child: InkWell(
        key: ValueKey('search-recent-${entry.storageKey}'),
        onTap: () => _openRecentSearch(entry),
        onLongPress: () => _confirmRemoveRecent(entry),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              ProfileAvatarWidget(
                text: entry.title,
                imagePath: entry.photo,
                imageWidth: 48,
                imageHeight: 48,
                radius: 24,
                authenticatedImage: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Palette.primaryText,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _recentSearchSubtitle(entry),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Palette.accentText,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.history,
                size: 20,
                color: Palette.accentText,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmRemoveRecent(SearchRecentEntry entry) {
    showConfirmationDialog(
      context: context,
      title: 'Remove from Recent Searches',
      titleFontWeight: FontWeight.w500,
      titleColor: Palette.primaryText,
      titleFontSize: 17,
      subtitle: 'Remove "${entry.title}" from your recent searches?',
      subtitleFontWeight: FontWeight.normal,
      subtitleFontSize: 15,
      contentGap: 16,
      confirmText: 'Remove',
      confirmColor: Palette.banned,
      cancelText: 'Cancel',
      cancelColor: Palette.accent,
      onConfirm: () async {
        final store = _recentStore;
        if (store != null) {
          try {
            final updated = await store.remove(entry.storageKey);
            if (!mounted) return;
            setState(() => _recentSearches = updated);
          } catch (error) {
            debugPrint('Could not remove local search recent: $error');
          }
        }
        if (mounted) Navigator.of(context).pop();
      },
      onCancel: () => Navigator.of(context).pop(),
    );
  }

  Future<void> _openRecentSearch(SearchRecentEntry entry) async {
    if (entry.kind == 'user') {
      final firstName = entry.firstName?.trim().isNotEmpty == true
          ? entry.firstName!.trim()
          : entry.title;
      final user = UserModel(
        username: entry.username ?? entry.title,
        screenFirstName: firstName,
        screenLastName: entry.lastName ?? '',
        email: '',
        photo: entry.photo,
        status: 'offline',
        bio: '',
        maxFileSize: 0,
        automaticDownloadEnable: false,
        lastSeenPrivacy: '',
        readReceiptsEnablePrivacy: false,
        storiesPrivacy: '',
        picturePrivacy: '',
        invitePermissionsPrivacy: '',
        phone: '',
        id: entry.id,
      );
      await _createNewChat(user);
      return;
    }

    final recentChat = ChatModel(
      id: entry.id,
      title: entry.title,
      userIds: List<String>.from(entry.userIds),
      type: ChatType.getType(entry.roomType),
      messages: <MessageModel>[],
      photo: entry.photo,
    );
    final messageId = entry.messageId?.trim() ?? '';
    if (messageId.isNotEmpty) {
      await _openSearchMessage(recentChat, messageId);
    } else {
      await _openSearchRoom(recentChat);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<HomeState>(
      homeViewModelProvider,
      (_, state) {
        groupsGlobalSearchResults = state.groupsGlobalSearchResults;
        usersGlobalSearchResults = state.usersGlobalSearchResults;
        channelsGlobalSearchResults = state.channelsGlobalSearchResults;
        localSearchResultsChats = state.localSearchResultsChats;
        localSearchResultsMessages = state.localSearchResultsMessages;
        localSearchResultsChatTitleMatches =
            state.localSearchResultsChatTitleMatches;
        localSearchResultsChatMessagesMatches =
            state.localSearchResultsChatMessagesMatches;
        remoteSearchResults = state.searchResults;
        setState(() {});
      },
    );

    ChatKeys.resetChatTilePrefixSubvalue();
    return Scaffold(
      backgroundColor: Palette.secondary,
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            context.pop(); // Navigate back when pressed
          },
        ),
        title: TextField(
          controller: searchController,
          decoration: const InputDecoration(
            hintText: 'Search',
            hintStyle: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w400,
                color: Palette.accentText),
            border: InputBorder.none,
            focusedBorder: InputBorder.none,
            enabledBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          cursorColor: Palette.accent,
          style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w400,
              color: Palette.primaryText),
          onChanged: _scheduleSearch,
          onSubmitted: (value) {
            _searchDebounce?.cancel();
            _lastSearchQuery = value.trim();
            filterView(value.trim());
          },
        ),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          dividerHeight: 0,
          tabAlignment: TabAlignment.start,
          padding: const EdgeInsets.only(left: 4.0, right: 4.0),
          indicator: const BoxDecoration(
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(3),
              topRight: Radius.circular(3),
            ),
            border: Border(
              top: BorderSide(
                color: Palette.primary,
                width: 4.0,
              ),
            ),
          ),
          indicatorPadding: const EdgeInsets.only(top: 44),
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 15,
            color: Palette.primary,
          ),
          unselectedLabelColor: Palette.accentText,
          physics: const BouncingScrollPhysics(),
          labelPadding:
              const EdgeInsets.only(left: 18.0, right: 18.0, top: 2.0),
          tabs: tabs,
        ),
      ),
      body: Column(
        children: [
          const CallOverlay(),
          Expanded(
            child: FutureBuilder<List<UserModel>>(
              future: _usersFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child:
                        CircularProgressIndicator(), // Show a loading indicator while data is loading
                  );
                } else if (snapshot.hasError) {
                  return Center(
                    child: Text(
                      'Error loading users: ${snapshot.error}',
                      style: const TextStyle(color: Colors.red),
                    ),
                  );
                } else {
                  if (!_isUserContentSet) {
                    userChats = isAdmin
                        ? _generateUsersList(snapshot.data!, false)
                        : [];
                    _isUserContentSet = true;
                  }
                  return TabBarView(
                    controller: _tabController,
                    children: List.generate(tabsLength, (index) {
                      final searchState = ref.watch(homeViewModelProvider);
                      Widget emptyResults() => const Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                LottieViewer(
                                  path: 'assets/json/utyan_empty.json',
                                  width: 100,
                                  height: 100,
                                ),
                                TitleElement(
                                  name: 'No results',
                                  color: Palette.primaryText,
                                  fontSize: Sizes.primaryText - 2,
                                  fontWeight: FontWeight.bold,
                                  padding: EdgeInsets.only(bottom: 0, top: 10),
                                ),
                              ],
                            ),
                          );

                      // An empty query shows the locally saved results that
                      // the user explicitly opened before. Search terms are
                      // never stored, and this section is only shown in Chats.
                      if (searchController.text.trim().isEmpty) {
                        if (index == 0 && _recentSearches.isNotEmpty) {
                          return _buildRecentSearches();
                        }
                        return emptyResults();
                      }

                      if (index == 1) {
                        // This tab is channel-only; group results are filtered
                        // out by HomeRemoteRepository before reaching this view.
                        if (searchState.isSearchLoading &&
                            channelsGlobalSearchResults.isEmpty) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (channelsGlobalSearchResults.isEmpty) {
                          return emptyResults();
                        }
                        return SingleChildScrollView(
                          controller: _tabScrollControllers[index],
                          child: Column(
                            children: [
                              sectionName('Channels'),
                              ..._generateChatsList(
                                channelsGlobalSearchResults,
                                0,
                              ),
                            ],
                          ),
                        );
                      }

                      if (index == 0) {
                        // Chats is the combined search view. People results
                        // appear here and open/create a real DM on selection.
                        final hasResults =
                            usersGlobalSearchResults.isNotEmpty ||
                            groupsGlobalSearchResults.isNotEmpty ||
                            channelsGlobalSearchResults.isNotEmpty ||
                            localSearchResultsChats.isNotEmpty ||
                            localSearchResultsMessages.isNotEmpty ||
                            remoteSearchResults.isNotEmpty;
                        if (searchState.isSearchLoading && !hasResults) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (!hasResults) return emptyResults();

                        return SingleChildScrollView(
                          controller: _tabScrollControllers[index],
                          child: Column(
                            children: [
                              if (usersGlobalSearchResults.isNotEmpty)
                                UserChats(
                                  chatSections: _generateUsersList(
                                    usersGlobalSearchResults,
                                    true,
                                  ),
                                ),
                              if (groupsGlobalSearchResults.isNotEmpty ||
                                  channelsGlobalSearchResults.isNotEmpty) ...[
                                sectionName('Global Search'),
                                ..._generateChatsList(
                                  groupsGlobalSearchResults,
                                  0,
                                ),
                                ..._generateChatsList(
                                  channelsGlobalSearchResults,
                                  groupsGlobalSearchResults.length,
                                ),
                              ],
                              if (localSearchResultsMessages.isNotEmpty ||
                                  localSearchResultsChats.isNotEmpty ||
                                  remoteSearchResults.isNotEmpty) ...[
                                sectionName('Messages'),
                                ..._generateChatTiles(
                                  localSearchResultsChats,
                                  localSearchResultsMessages,
                                  localSearchResultsChatTitleMatches,
                                  localSearchResultsChatMessagesMatches,
                                  groupsGlobalSearchResults.length +
                                      channelsGlobalSearchResults.length,
                                ),
                                ..._generateChatsList(
                                  remoteSearchResults,
                                  groupsGlobalSearchResults.length +
                                      channelsGlobalSearchResults.length +
                                      localSearchResultsChats.length,
                                  openMatchedMessage: true,
                                ),
                              ],
                            ],
                          ),
                        );
                      }

                      // Media, Files, Music and Voice reuse the message-result
                      // layout without injecting people or unrelated rooms.
                      final hasMessageResults =
                          localSearchResultsChats.isNotEmpty ||
                          localSearchResultsMessages.isNotEmpty ||
                          remoteSearchResults.isNotEmpty;
                      if (searchState.isSearchLoading && !hasMessageResults) {
                        return const Center(
                          child: CircularProgressIndicator(),
                        );
                      }
                      if (!hasMessageResults) return emptyResults();

                      return SingleChildScrollView(
                        controller: _tabScrollControllers[index],
                        child: Column(
                          children: [
                            ..._generateChatTiles(
                              localSearchResultsChats,
                              localSearchResultsMessages,
                              localSearchResultsChatTitleMatches,
                              localSearchResultsChatMessagesMatches,
                              0,
                            ),
                            ..._generateChatsList(
                              remoteSearchResults,
                              localSearchResultsChats.length,
                              openMatchedMessage: true,
                            ),
                          ],
                        ),
                      );
                    }),
                  );
                }
              },
            ),
          )
        ],
      ),
    );
  }


  ChatModel _searchPreviewChat(ChatModel searchChat, MessageModel message) {
    final roomId = searchChat.id ?? '';
    final cached = roomId.isEmpty
        ? null
        : ref.read(chatsViewModelProvider.notifier).getChatById(roomId);
    if (cached == null) {
      return searchChat.copyWith(messages: <MessageModel>[message]);
    }
    return cached.copyWith(
      title: searchChat.title.isNotEmpty ? searchChat.title : cached.title,
      photo: searchChat.photo ?? cached.photo,
      type: searchChat.type,
      messages: <MessageModel>[message],
      memberCount: cached.memberCount > 0
          ? cached.memberCount
          : searchChat.memberCount,
      isVerified: cached.isVerified || searchChat.isVerified,
    );
  }

  Future<void> _openSearchRoom(ChatModel selectedChat) async {
    final roomId = selectedChat.id?.trim() ?? '';
    if (roomId.isEmpty) return;

    await _recordRecent(
      SearchRecentEntry.room(
        id: roomId,
        title: selectedChat.title,
        roomType: selectedChat.type.type,
        photo: selectedChat.photo,
        userIds: selectedChat.userIds,
      ),
    );
    if (!mounted) return;

    final chats = ref.read(chatsViewModelProvider.notifier);
    final cachedChat = chats.getChatById(roomId);
    final targetChat = cachedChat ??
        selectedChat.copyWith(
          messages: List<MessageModel>.from(selectedChat.messages),
        );
    if (cachedChat == null) {
      // Public groups/channels are not always in the user's room list. Add
      // the result first so the native history controller can load its room.
      chats.addChat(targetChat);
    }

    context.pushReplacement(
      Routes.chatScreen,
      extra: [targetChat, widget.forwardedMessages],
    );
  }

  Future<void> _openSearchMessage(ChatModel selectedChat, String messageId) async {
    final roomId = selectedChat.id?.trim() ?? '';
    final targetMessageId = messageId.trim();
    if (roomId.isEmpty || targetMessageId.isEmpty) return;

    await _recordRecent(
      SearchRecentEntry.room(
        id: roomId,
        title: selectedChat.title,
        roomType: selectedChat.type.type,
        photo: selectedChat.photo,
        userIds: selectedChat.userIds,
        messageId: targetMessageId,
      ),
    );
    if (!mounted) return;

    final chats = ref.read(chatsViewModelProvider.notifier);
    final cachedChat = chats.getChatById(roomId);
    final targetChat = cachedChat ?? selectedChat;
    if (cachedChat == null) {
      // ChattingController.loadOldMsgs requires this room in the native cache.
      chats.addChat(targetChat);
    }

    context.pushReplacement(
      Routes.chatScreen,
      extra: <String, dynamic>{
        'chat': targetChat,
        'message_id': targetMessageId,
      },
    );
  }

  String? _searchSenderLabel(MessageModel message) {
    final displayName = message.searchSenderDisplayName?.trim() ?? '';
    if (displayName.isNotEmpty) return displayName;

    final username = message.searchSenderUsername?.trim() ?? '';
    if (username.isNotEmpty) return username;

    final cachedUser = ref
        .read(chatsViewModelProvider.notifier)
        .getOtherUsers()[message.senderId];
    if (cachedUser != null) {
      final cachedName = cachedUser.screenFirstName.trim().isNotEmpty
          ? cachedUser.screenFirstName.trim()
          : cachedUser.username.trim();
      if (cachedName.isNotEmpty) return cachedName;
    }

    // Let ChatTileWidget render immediately with a safe fallback and resolve
    // the sender asynchronously without hiding the row behind a skeleton.
    return null;
  }

  List<Widget> _generateChatsList(
    List<ChatModel> chats,
    int startIndex, {
    bool openMatchedMessage = false,
  }) {
    List<Widget> chatTiles = [];
    int index = startIndex;
    for (final chat in chats) {
      final Random random = Random();
      DateTime currentDate = DateTime.now().subtract(const Duration(days: 7));
      final MessageModel fakeMessage = MessageModel(
        senderId: ref.read(userProvider)!.id ?? '1234',
        messageType: MessageType.normal,
        messageContentType: MessageContentType.text,
        content: TextContent("Hello! This is a fake message."),
        timestamp: currentDate.add(Duration(
          hours: random.nextInt(24),
          minutes: random.nextInt(60),
        )),
        userStates: {},
      );
      final roomId = chat.id ?? '';
      final cachedChat = roomId.isEmpty
          ? null
          : ref.read(chatsViewModelProvider.notifier).getChatById(roomId);
      final MessageModel? matchedMessage = chat.messages.isNotEmpty
          ? chat.messages.last
          : (cachedChat?.messages.isNotEmpty == true
              ? cachedChat!.messages.last
              : null);
      final message = matchedMessage ?? fakeMessage;
      // Do not seed an empty channel/DM result with the visual placeholder.
      // That would insert "Hello! This is a fake message" into real history.
      final displayChat = matchedMessage == null
          ? (cachedChat ?? chat)
          : _searchPreviewChat(chat, matchedMessage);
      final openMessageId =
          widget.forwardedMessages?.isNotEmpty == true ||
                  chat.messages.isEmpty
              ? null
              : message.id;
      chatTiles.add(
        ChatTileWidget(
          key: ValueKey(ChatKeys.chatTilePrefix.value +
              ChatKeys.chatTilePrefixSubvalue +
              index.toString()),
          chatModel: displayChat,
          displayMessage: message,
          sentByUser: message.senderId == ref.read(userProvider)!.id,
          senderID: message.senderId,
          // Message hits carry sender identity in search.php. Room-only rows
          // keep the normal sender lookup; message hits render immediately.
          senderNameOverride:
              matchedMessage == null ? null : _searchSenderLabel(message),
          openMessageId: openMessageId,
          onChatSelectedWithMessage: openMessageId == null
              ? null
              : (selectedChat, messageId) =>
                  _openSearchMessage(selectedChat, messageId),
          onChatSelected: _openSearchRoom,
          // Room-only hits use the supplied callback; message hits must keep
          // ChatTileWidget's exact-message jump path.
          forceSelectionCallback:
              !openMatchedMessage || openMessageId == null,
          highlights: shiftHighlights(
            message.messageContentType.content,
            kmp(
              message.content?.getContent() ?? '',
              searchController.text,
            ),
          ),
          titleHighlights: kmp(
            chat.title,
            searchController.text,
          ),
          isMessageDisplayed: matchedMessage != null,
        ),
      );
      index++;
    }
    return chatTiles;
  }

  void _getSearchResults(String query, List<String> searchSpace,
      String filterType, bool isGlobalSearch) async {
    ref
        .read(homeViewModelProvider.notifier)
        .fetchSearchResults(query, searchSpace, filterType, isGlobalSearch);
  }

  List<Widget> _generateChatTiles(
    List<ChatModel> localSearchResultsChats,
    List<MessageModel> localSearchResultsMessages,
    List<List<MapEntry<int, int>>> localSearchResultsChatTitleMatches,
    List<List<MapEntry<int, int>>> localSearchResultsChatMessagesMatches,
    int startIndex,
  ) {
    List<Widget> chatTiles = [];
    int index = startIndex;
    int i = 0;
    for (final chat in localSearchResultsChats) {
      final MessageModel message = localSearchResultsMessages[i];
      final List<MapEntry<int, int>> chatTitleMatches =
          localSearchResultsChatTitleMatches[i];
      final List<MapEntry<int, int>> chatMessagesMatches =
          localSearchResultsChatMessagesMatches[i];
      final bool isForwarding = (widget.forwardedMessages?.length ?? 0) > 0;
      final displayChat = _searchPreviewChat(chat, message);
      final openMessageId = !isForwarding ? message.id : null;
      tile(isForwarding) => ChatTileWidget(
            key: ValueKey(ChatKeys.chatTilePrefix.value +
                ChatKeys.chatTilePrefixSubvalue +
                index.toString()),
            chatModel: displayChat,
            displayMessage: message,
            sentByUser: message.senderId == ref.read(userProvider)!.id,
            senderID: message.senderId,
            senderNameOverride: _searchSenderLabel(message),
            openMessageId: openMessageId,
            onChatSelectedWithMessage: openMessageId == null
                ? null
                : (selectedChat, messageId) =>
                    _openSearchMessage(selectedChat, messageId),
            highlights: chatMessagesMatches,
            titleHighlights: chatTitleMatches,
            onChatSelected: (_) {},
            isForwarding: isForwarding,
          );
      chatTiles.add(
        isForwarding
            ? InkWell(
                onTap: () {
                  context.pushReplacement(Routes.chatScreen, extra: [
                    chat,
                    widget.forwardedMessages,
                  ]);
                },
                child: tile(isForwarding),
              )
            : tile(isForwarding),
      );
      index++;
      i++;
    }
    return chatTiles;
  }

  List<Map<String, dynamic>> _generateUsersList(
    List<UserModel> users,
    bool isRemote, {
    bool adminActions = false,
  }) {
    UserModel myUser = ref.read(userProvider)!;
    final onTap = (isAdmin && (!isRemote || adminActions))
        ? (UserModel user) => changeUserAccountStatusDialog(
              user.email,
              user.accountStatus,
              userId: user.id,
            )
        : (UserModel user) => _createNewChat(user);
    final usersBlocks = <Map<String, dynamic>>[
      {"options": <Map<String, dynamic>>[]}
    ];
    for (UserModel user in users) {
      if (user.id == myUser.id) continue;

      Color subtextColor = Palette.accentText;

      if (user.accountStatus == 'banned') {
        subtextColor = Palette.banned;
      } else if (user.accountStatus == 'deactivated') {
        subtextColor = Palette.deactivated;
      } else if (user.accountStatus == 'active') {
        subtextColor = Palette.active;
      }
      var option = <String, dynamic>{
        "avatar": true,
        "text": user.username,
        "imagePath": null,
        "subtext": user.accountStatus,
        'subtextColor': subtextColor,
        "trailingFontSize": 13.0,
        "trailingPadding": const EdgeInsets.only(bottom: 20.0),
        "trailingColor": Palette.accentText,
        "color": Palette.primaryText,
        "fontSize": 18.0,
        "subtextFontSize": 14.0,
        "fontWeight": FontWeight.w500,
        "imageWidth": 55.0,
        "imageHeight": 55.0,
        "onTap": () => onTap(user),
      };
      if (isRemote) {
        usersBlocks[0]["options"].add(option);
      } else {
        fullUserChats[0]["options"].add(option);
        userChats = fullUserChats;
      }
    }
    if (isRemote) {
      return usersBlocks;
    }
    return userChats;
  }

  void filterView(String query) {
    final currentTabIndex = _tabController.index;
    const allSearchSpace = <String>['channels', 'groups', 'chats'];
    switch (currentTabIndex) {
      case 0:
        // All conversations, public rooms, matching messages and people.
        _getSearchResults(query, allSearchSpace, 'text', true);
        break;
      case 1:
        // The Channels tab only displays channels, not groups.
        _getSearchResults(query, <String>['channels'], 'text', true);
        break;
      case 2:
        _getSearchResults(query, allSearchSpace, 'image,video', false);
        break;
      case 3:
        _getSearchResults(query, allSearchSpace, 'file', false);
        break;
      case 4:
        _getSearchResults(query, allSearchSpace, 'music', false);
        break;
      case 5:
        _getSearchResults(query, allSearchSpace, 'voice', false);
        break;
      default:
        break;
    }
  }

  void filterUserChats(String query) {
    var filteredChats = <Map<String, dynamic>>[
      {"options": <Map<String, dynamic>>[]}
    ];
    if (query.isEmpty) {
      filteredChats = List.from(fullUserChats);
    } else {
      filteredChats[0]["options"] = fullUserChats[0]["options"].where((option) {
        String text = option["text"].toLowerCase();
        return text.contains(query.toLowerCase());
      }).toList();
    }
    setState(() {
      userChats = filteredChats;
    });
  }

  void search(String query) {
    if (query.isNotEmpty) {
      _getSearchResults(query, ['channels'], 'channel', true);
    }
  }

  String randomPrivacy() {
    List<String> privacyOptions = ['Everyone', 'Contacts', 'Nobody'];
    return privacyOptions[Random().nextInt(privacyOptions.length)];
  }

  Future<Uint8List?> loadAssetImageBytes(String path) async {
    try {
      ByteData data = await rootBundle.load(path);
      return data.buffer.asUint8List();
    } catch (e) {
      return null; // Return null if image loading fails
    }
  }

  void changeUserAccountStatusDialog(String user, String? accountStatus,
      {String? userId}) {
    if (accountStatus == null || accountStatus.isEmpty) {
      showToastMessage('User account status is not available');
      return;
    }

    showConfirmationDialog(
      context: context,
      title: 'Suspend user',
      titleFontWeight: FontWeight.normal,
      titleColor: Palette.primaryText,
      titleFontSize: 18.0,
      subtitle: 'Banning $user cannot be reversed!!',
      subtitleFontWeight: FontWeight.bold,
      subtitleFontSize: 16.0,
      contentGap: 20.0,
      actionsAlignment: MainAxisAlignment.spaceBetween,
      confirmText: 'Ban',
      confirmColor: const Color.fromRGBO(238, 104, 111, 1),
      confirmPadding: const EdgeInsets.only(left: 40.0),
      cancelText: accountStatus == 'deactivated' ? 'Activate' : 'Deactivate',
      onCancelButtonKey: GlobalKeyCategoryManager.addKey('deactivateButton'),
      onConfirmButtonKey: GlobalKeyCategoryManager.addKey('banButton'),
      cancelColor: const Color.fromRGBO(100, 181, 239, 1),
      onConfirm: () {
        if (accountStatus == 'banned') {
          showToastMessage('User is already banned');
          return;
        }
        changeUserAccountStatusConfirmationDialog('BAN', user, userId: userId);
      },
      onCancel: () {
        if (accountStatus == 'banned') {
          showToastMessage(
              'User is banned and cannot be activated or deactivated');
          return;
        }
        changeUserAccountStatusConfirmationDialog(
            accountStatus == 'deactivated' ? 'ACTIVATE' : 'DEACTIVATE', user,
            userId: userId);
      },
    );
  }

  void changeUserAccountStatusConfirmationDialog(String action, String user,
      {String? userId}) {
    showConfirmationDialog(
      context: context,
      title: 'Suspend user',
      titleFontWeight: FontWeight.normal,
      titleColor: Palette.primaryText,
      titleFontSize: 18.0,
      subtitle: 'Are you sure you want to $action $user?',
      subtitleFontWeight: FontWeight.bold,
      subtitleFontSize: 16.0,
      contentGap: 20.0,
      actionsAlignment: MainAxisAlignment.spaceBetween,
      confirmText: action,
      confirmColor: const Color.fromRGBO(238, 104, 111, 1),
      confirmPadding: const EdgeInsets.only(left: 40.0),
      cancelText: 'Cancel',
      onCancelButtonKey:
          GlobalKeyCategoryManager.addKey('cancel${action}Button'),
      onConfirmButtonKey:
          GlobalKeyCategoryManager.addKey('confirm${action}Button'),
      cancelColor: const Color.fromRGBO(100, 181, 239, 1),
      onConfirm: () async {
        if (userId != null) {
          if (action == 'BAN') {
            await ref
                .read(userViewModelProvider.notifier)
                .banUser(userId: userId);
          } else if (action == 'ACTIVATE') {
            await ref
                .read(userViewModelProvider.notifier)
                .activateUser(userId: userId);
          } else if (action == 'DEACTIVATE') {
            await ref
                .read(userViewModelProvider.notifier)
                .deactivateUser(userId: userId);
          }
          ref.read(userViewModelProvider.notifier).fetchUsers().then((users) {
            fullUserChats = <Map<String, dynamic>>[
              {"options": <Map<String, dynamic>>[]}
            ];
            setState(() {
              userChats = _generateUsersList(users, false);
            });
          });
        }
        if (mounted) {
          // Close the confirmation dialog
          context.pop();
          // Close the initial dialog
          context.pop();
        }
      },
      onCancel: () {
        context.pop();
        context.pop();
      },
    );
  }
}
