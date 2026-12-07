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
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/auth/view/widget/confirmation_dialog.dart';
import 'package:telware_cross_platform/features/auth/view/widget/title_element.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/call_overlay_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/home/models/home_state.dart';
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
  final ScrollController scrollController = ScrollController();
  final TextEditingController searchController = TextEditingController();
  late int tabsLength;
  late List<Tab> tabs = [
    if (tabsLength == 7) const Tab(text: 'Users'),
    const Tab(text: 'Chats'),
    const Tab(text: 'Channels'),
    const Tab(text: 'Media'),
    const Tab(text: 'Files'),
    const Tab(text: 'Music'),
    const Tab(text: 'Voice'),
  ];
  late bool isAdmin;

  Future<List<UserModel>> _usersFuture = Future.value(<UserModel>[]);
  bool _isUserContentSet = false;

  bool get _isForwardMode => widget.forwardedMessages?.isNotEmpty == true;

  bool _isForwardSearchActive = false;
  bool _isForwardSearching = false;
  List<ChatModel> _forwardSearchChats = <ChatModel>[];
  List<ChatModel> _forwardSearchRooms = <ChatModel>[];
  List<UserModel> _forwardSearchUsers = <UserModel>[];


  @override
  void initState() {
    super.initState();
    isAdmin = ref.read(userProvider)!.isAdmin;
    tabsLength = isAdmin ? 7 : 6;
    tabs = [
      if (tabsLength == 7) const Tab(text: 'Users'),
      const Tab(text: 'Chats'),
      const Tab(text: 'Channels'),
      const Tab(text: 'Media'),
      const Tab(text: 'Files'),
      const Tab(text: 'Music'),
      const Tab(text: 'Voice'),
    ];
    _tabController = TabController(vsync: this, length: tabsLength);
    fullUserChats = <Map<String, dynamic>>[
      {"options": <Map<String, dynamic>>[]}
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isForwardMode && ref.read(chatsViewModelProvider).isEmpty) {
        unawaited(ref.read(chattingControllerProvider).getUserChats());
      }
      if (isAdmin && !_isForwardMode) {
        setState(() {
          _usersFuture = ref.read(userViewModelProvider.notifier).fetchUsers();
        });
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _createNewChat(UserModel userInfo) {
    final myUser = ref.read(userProvider)!;
    // Reuse an existing Zenora DM when one exists; otherwise ChatScreen opens
    // the DM through dm_open.php before it submits the forwarded messages.
    final ChatModel chat = ref
        .read(chatsViewModelProvider.notifier)
        .getChat(myUser, userInfo, ChatType.private);
    debugPrint('Opening Chat: $chat');
    context.pushReplacement(
      Routes.chatScreen,
      extra: [chat, widget.forwardedMessages],
    );
  }

  void _selectForwardDestination(ChatModel chat) {
    final messages = widget.forwardedMessages;
    if (!_isForwardMode || messages == null || messages.isEmpty) return;
    context.pushReplacement(
      Routes.chatScreen,
      extra: [chat, messages],
    );
  }

  Map<String, dynamic> _searchMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (key, value) => MapEntry(key.toString(), value),
      );
    }
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _searchRows(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.map(_searchMap).toList();
  }

  bool _searchBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final normalized = (value ?? '').toString().trim().toLowerCase();
    return normalized == '1' || normalized == 'true' || normalized == 'yes';
  }

  int _searchInt(dynamic value) =>
      int.tryParse((value ?? '').toString()) ?? 0;

  ChatModel _forwardChatFromSearchRow(
    Map<String, dynamic> row, {
    required bool isRoom,
  }) {
    final currentUserId = ref.read(userProvider)?.id ?? '';
    final id = (row['id'] ?? '').toString();
    final rawType = (row['type'] ?? 'dm').toString().toLowerCase();
    final isSaved = rawType == 'saved';
    final peerId = (row['other_user_id'] ?? '').toString();
    final title = (row['name'] ??
            row['title'] ??
            row['display_name'] ??
            row['username'] ??
            'Chat')
        .toString()
        .trim();
    final rawAvatar =
        (row['avatar_url'] ?? row['avatar_path'] ?? '').toString();
    final avatar = rawAvatar.isEmpty
        ? ''
        : ZenoraApiClient.instance.avatarThumbnailUrl(rawAvatar);
    final userIds = peerId.isNotEmpty && peerId != '0'
        ? <String>[currentUserId, peerId]
        : <String>[currentUserId];

    return ChatModel(
      id: id,
      title: title.isEmpty ? 'Chat' : title,
      userIds: userIds,
      type: isSaved
          ? ChatType.private
          : ChatType.getType(isRoom ? rawType : 'private'),
      messages: <MessageModel>[],
      photo: avatar.isEmpty ? null : avatar,
      memberCount: _searchInt(row['member_count']),
      isVerified: _searchBool(row['is_verified']),
      blockedByMe: _searchBool(row['blocked_by_me']),
      blockedMe: _searchBool(row['blocked_me']),
      canSendMessages: !isRoom || _searchBool(row['is_member']),
    );
  }

  UserModel _forwardUserFromSearchRow(Map<String, dynamic> row) {
    final id = (row['id'] ?? '').toString();
    final username = (row['username'] ?? '').toString();
    final displayName =
        (row['display_name'] ?? username).toString().trim();
    final rawAvatar = (row['avatar_path'] ?? '').toString();
    final avatar = rawAvatar.isEmpty
        ? null
        : ZenoraApiClient.instance.avatarThumbnailUrl(rawAvatar);

    return UserModel(
      id: id,
      username: username.isEmpty ? displayName : username,
      screenFirstName: displayName.isEmpty ? username : displayName,
      screenLastName: '',
      email: '',
      photo: avatar,
      status: 'offline',
      bio: (row['bio'] ?? '').toString(),
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: '',
      isAdmin: false,
      accountStatus: 'active',
    );
  }

  Future<void> _searchForwardDestinations(String query) async {
    final normalizedQuery = query.trim();
    if (normalizedQuery.isEmpty) {
      setState(() {
        _isForwardSearchActive = false;
        _isForwardSearching = false;
        _forwardSearchChats = <ChatModel>[];
        _forwardSearchRooms = <ChatModel>[];
        _forwardSearchUsers = <UserModel>[];
      });
      return;
    }

    setState(() {
      _isForwardSearchActive = true;
      _isForwardSearching = true;
      _forwardSearchChats = <ChatModel>[];
      _forwardSearchRooms = <ChatModel>[];
      _forwardSearchUsers = <UserModel>[];
    });

    try {
      final payload = await ZenoraApiClient.instance.searchDirectory(
        query: normalizedQuery,
        scope: 'all',
        limit: 30,
      );
      final results = _searchMap(payload['results']);
      final cachedChats = ref.read(chatsViewModelProvider);
      final cachedById = <String, ChatModel>{
        for (final chat in cachedChats)
          if (chat.id != null && chat.id!.isNotEmpty) chat.id!: chat,
      };
      final currentUserId = ref.read(userProvider)?.id ?? '';
      final currentUserIdInt = _searchInt(currentUserId);
      final isCurrentUserAdmin = ref.read(userProvider)?.isAdmin == true;

      final nextChats = <ChatModel>[];
      for (final row in _searchRows(results['chats'])) {
        final id = (row['id'] ?? '').toString();
        if (id.isEmpty || id == '0') continue;
        final cached = cachedById[id];
        final chat = cached ?? _forwardChatFromSearchRow(row, isRoom: false);
        if (!chat.blockedByMe && !chat.blockedMe) nextChats.add(chat);
      }

      final nextRooms = <ChatModel>[];
      for (final row in _searchRows(results['rooms'])) {
        final id = (row['id'] ?? '').toString();
        if (id.isEmpty || id == '0') continue;
        final isMember = _searchBool(row['is_member']);
        final isOwner =
            _searchInt(row['owner_user_id']) == currentUserIdInt;
        // A public room that the user has not joined cannot receive a forward.
        if (!isMember && !isOwner && !isCurrentUserAdmin) continue;
        final cached = cachedById[id];
        final chat = cached ?? _forwardChatFromSearchRow(row, isRoom: true);
        if (!chat.blockedByMe && !chat.blockedMe) nextRooms.add(chat);
      }

      final existingDmPeerIds = <String>{
        for (final chat in cachedChats)
          if (chat.type == ChatType.private && chat.userIds.length > 1)
            ...chat.userIds.where((id) => id != currentUserId),
      };
      for (final chat in nextChats) {
        if (chat.type == ChatType.private && chat.userIds.length > 1) {
          existingDmPeerIds.addAll(
            chat.userIds.where((id) => id != currentUserId),
          );
        }
      }

      final nextUsers = <UserModel>[];
      for (final row in _searchRows(results['users'])) {
        final id = (row['id'] ?? '').toString();
        if (id.isEmpty || id == currentUserId || id == '0') continue;
        if (_searchBool(row['blocked_by_me']) ||
            _searchBool(row['blocked_me']) ||
            existingDmPeerIds.contains(id)) {
          continue;
        }
        nextUsers.add(_forwardUserFromSearchRow(row));
      }

      if (!mounted) return;
      setState(() {
        _forwardSearchChats = nextChats;
        _forwardSearchRooms = nextRooms;
        _forwardSearchUsers = nextUsers;
        _isForwardSearching = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Zenora forward destination search failed: $error');
      debugPrint(stackTrace.toString());
      if (!mounted) return;
      setState(() {
        _forwardSearchChats = <ChatModel>[];
        _forwardSearchRooms = <ChatModel>[];
        _forwardSearchUsers = <UserModel>[];
        _isForwardSearching = false;
      });
      showToastMessage('Failed to search ZenoraChat destinations.');
    }
  }

  Widget _forwardEmptyState() {
    return const Center(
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
  }

  Widget _forwardChatsTab(List<ChatModel> cachedChats) {
    final chats = _isForwardSearchActive
        ? _forwardSearchChats
        : cachedChats
            .where((chat) =>
                chat.type == ChatType.private &&
                !chat.blockedByMe &&
                !chat.blockedMe)
            .toList();
    final children = <Widget>[];
    if (_isForwardSearchActive && _forwardSearchUsers.isNotEmpty) {
      children.add(
        UserChats(
          chatSections: _generateUsersList(_forwardSearchUsers, true),
        ),
      );
    }
    children.addAll(_generateChatsList(chats, 0));
    if (children.isEmpty) return _forwardEmptyState();
    return SingleChildScrollView(
      child: Column(children: children),
    );
  }

  Widget _forwardRoomsTab(List<ChatModel> cachedChats) {
    final rooms = _isForwardSearchActive
        ? _forwardSearchRooms
        : cachedChats
            .where((chat) =>
                (chat.type == ChatType.group ||
                    chat.type == ChatType.channel) &&
                !chat.blockedByMe &&
                !chat.blockedMe)
            .toList();
    if (rooms.isEmpty) return _forwardEmptyState();
    return SingleChildScrollView(
      child: Column(children: _generateChatsList(rooms, 0)),
    );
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

  @override
  Widget build(BuildContext context) {
    final cachedForwardChats = ref.watch(chatsViewModelProvider);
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
          onSubmitted: (value) {
            filterView(value);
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
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !_isForwardMode) {
                  return const Center(
                    child:
                        CircularProgressIndicator(), // Show a loading indicator while data is loading
                  );
                } else if (snapshot.hasError && !_isForwardMode) {
                  return Center(
                    child: Text(
                      'Error loading users: ${snapshot.error}',
                      style: const TextStyle(color: Colors.red),
                    ),
                  );
                } else if ((!snapshot.hasData || snapshot.data!.isEmpty) &&
                    isAdmin &&
                    !_isForwardMode) {
                  return const Center(
                    child: LottieViewer(
                      path: 'assets/json/utyan_empty.json',
                      width: 100,
                      height: 100,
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
                      if (_isForwardMode) {
                        if (index == 0 && isAdmin) {
                          if (_forwardSearchUsers.isEmpty) {
                            return _forwardEmptyState();
                          }
                          return SingleChildScrollView(
                            child: UserChats(
                              chatSections:
                                  _generateUsersList(_forwardSearchUsers, true),
                            ),
                          );
                        }
                        final destinationTab = index - (isAdmin ? 1 : 0);
                        if (destinationTab == 0) {
                          return _forwardChatsTab(cachedForwardChats);
                        }
                        if (destinationTab == 1) {
                          return _forwardRoomsTab(cachedForwardChats);
                        }
                        return _forwardEmptyState();
                      }
                      if (index == 0 && isAdmin) {
                        if (userChats[0]["options"].isEmpty) {
                          return const Column(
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
                          );
                        }
                        return SingleChildScrollView(
                          child: UserChats(chatSections: userChats),
                        );
                      } else {
                        if (groupsGlobalSearchResults.isEmpty &&
                            usersGlobalSearchResults.isEmpty &&
                            channelsGlobalSearchResults.isEmpty &&
                            localSearchResultsChats.isEmpty &&
                            localSearchResultsMessages.isEmpty &&
                            remoteSearchResults.isEmpty) {
                          return const Center(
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
                        }
                        return SingleChildScrollView(
                          child: Column(
                            children: [
                              UserChats(
                                chatSections: _generateUsersList(
                                    usersGlobalSearchResults, true),
                              ),
                              if (groupsGlobalSearchResults.isNotEmpty ||
                                  channelsGlobalSearchResults.isNotEmpty) ...[
                                sectionName('Global Search'),
                                ..._generateChatsList(
                                    groupsGlobalSearchResults, 0),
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
                                        localSearchResultsChats.length),
                              ],
                            ],
                          ),
                        );
                      }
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

  List<Widget> _generateChatsList(List<ChatModel> chats, int startIndex) {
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
      final message =
          chat.messages.isNotEmpty ? chat.messages.last : fakeMessage;
      final tile = ChatTileWidget(
        key: ValueKey(ChatKeys.chatTilePrefix.value +
            ChatKeys.chatTilePrefixSubvalue +
            index.toString()),
        chatModel: chat,
        displayMessage: message,
        sentByUser: message.senderId == ref.read(userProvider)!.id,
        senderID: message.senderId,
        onChatSelected: _selectForwardDestination,
        isForwarding: _isForwardMode,
        highlights: shiftHighlights(
          message.messageContentType.content,
          kmp(
            message.content!.getContent(),
            searchController.text,
          ),
        ),
        titleHighlights: kmp(
          chat.title,
          searchController.text,
        ),
        isMessageDisplayed: chat.messages.isNotEmpty,
      );
      chatTiles.add(
        _isForwardMode
            ? InkWell(
                onTap: () => _selectForwardDestination(chat),
                child: tile,
              )
            : tile,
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
      tile(isForwarding) => ChatTileWidget(
            key: ValueKey(ChatKeys.chatTilePrefix.value +
                ChatKeys.chatTilePrefixSubvalue +
                index.toString()),
            chatModel: chat,
            displayMessage: message,
            sentByUser: message.senderId == ref.read(userProvider)!.id,
            senderID: message.senderId,
            highlights: chatMessagesMatches,
            titleHighlights: chatTitleMatches,
            onChatSelected: (_) {},
            isForwarding: isForwarding,
          );
      chatTiles.add(
        isForwarding
            ? InkWell(
                onTap: () => _selectForwardDestination(chat),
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
    bool isRemote,
  ) {
    UserModel myUser = ref.read(userProvider)!;
    final onTap = (isAdmin && !isRemote)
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
    if (_isForwardMode) {
      unawaited(_searchForwardDestinations(query));
      return;
    }
    int currentTabIndex =
        _tabController.index + (isAdmin ? 0 : 1); // Get the current tab index
    List<String> allSearchSpace = ['channels', 'groups', 'chats'];
    switch (currentTabIndex) {
      case 0:
        filterUserChats(query);
        break;
      case 1:
        _getSearchResults(query, allSearchSpace, 'text', true);
        break;
      case 2:
        // channels
        _getSearchResults(query, ['channels', 'groups'], 'text', true);
        break;
      case 3:
        // media
        _getSearchResults(query, allSearchSpace, 'image,video', false);
        break;
      case 4:
        // files
        _getSearchResults(query, allSearchSpace, 'file', false);
        break;
      case 5:
        // music
        _getSearchResults(query, allSearchSpace, 'music', false);
        break;
      case 6:
        // voice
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
