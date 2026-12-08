import 'package:flutter/cupertino.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/home/models/home_state.dart';
import 'package:telware_cross_platform/features/home/repository/home_local_repository.dart';
import 'package:telware_cross_platform/features/home/repository/home_remote_repository.dart';

part 'home_view_model.g.dart';

@Riverpod(keepAlive: true)
class HomeViewModel extends _$HomeViewModel {
  int _searchRequestSequence = 0;

  @override
  HomeState build() => HomeState();

  List<UserModel> _mergeSearchUserPresence(
    List<UserModel> incoming,
    Map<String, UserModel> cachedUsers,
  ) {
    return incoming.map((user) {
      final id = user.id?.trim() ?? '';
      final cached = cachedUsers[id];
      if (id.isEmpty || cached == null) return user;
      return user.copyWith(
        status: cached.status,
        photo: user.photo ?? cached.photo,
        photoBytes: user.photoBytes ?? cached.photoBytes,
      );
    }).toList(growable: false);
  }

  List<ChatModel> _mergeSearchChatPresence(
    List<ChatModel> incoming,
    List<ChatModel> cachedChats,
  ) {
    final byId = <String, ChatModel>{
      for (final chat in cachedChats)
        if (chat.id != null && chat.id!.isNotEmpty) chat.id!: chat,
    };
    return incoming.map((chat) {
      final id = chat.id ?? '';
      final cached = byId[id];
      if (id.isEmpty || cached == null) return chat;
      final isPrivate = chat.type == ChatType.private;
      final isGroup = chat.type == ChatType.group;
      return chat.copyWith(
        userIds: cached.userIds.isNotEmpty ? cached.userIds : chat.userIds,
        isOnline: isPrivate ? cached.isOnline : chat.isOnline,
        presenceVisible: isPrivate ? cached.presenceVisible : chat.presenceVisible,
        lastSeenAt: isPrivate ? cached.lastSeenAt : chat.lastSeenAt,
        lastSeenUnix: isPrivate ? cached.lastSeenUnix : chat.lastSeenUnix,
        onlineRemainingSeconds:
            isPrivate ? cached.onlineRemainingSeconds : chat.onlineRemainingSeconds,
        otherLastReadId: isPrivate ? cached.otherLastReadId : chat.otherLastReadId,
        onlineMemberCount: isGroup
            ? cached.onlineMemberCount
            : chat.onlineMemberCount,
        memberCount: cached.memberCount > chat.memberCount
            ? cached.memberCount
            : chat.memberCount,
      );
    }).toList(growable: false);
  }

  /// Merge the local cache with the authenticated Zenora global index.
  /// A monotonically increasing request id prevents stale responses from
  /// replacing results for a newer query or tab.
  Future<void> fetchSearchResults(
    String query,
    List<String> searchSpace,
    String filterType,
    bool isGlobalSearch,
  ) async {
    final normalizedQuery = query.trim();
    final requestId = ++_searchRequestSequence;
    if (normalizedQuery.isEmpty) {
      state = HomeState();
      return;
    }

    final repository = ref.read(homeRemoteRepositoryProvider);
    final localSearchEnabled = searchSpace.contains('chats');
    state = HomeState(isSearchLoading: true, activeSearchQuery: normalizedQuery);
    try {
      final result = await repository.searchRequest(
        normalizedQuery,
        List<String>.from(searchSpace),
        filterType,
        isGlobalSearch,
      );
      if (requestId != _searchRequestSequence) return;

      final chatNotifier = ref.read(chatsViewModelProvider.notifier);
      final cachedChats = ref.read(chatsViewModelProvider);
      final cachedUsers = chatNotifier.getOtherUsers();
      final searchResults = _mergeSearchChatPresence(
        result.searchResults,
        cachedChats,
      );
      final groupsGlobalSearchResults = _mergeSearchChatPresence(
        result.groupsGlobalSearchResults,
        cachedChats,
      );
      final usersGlobalSearchResults = _mergeSearchUserPresence(
        result.usersGlobalSearchResults,
        cachedUsers,
      );
      final channelsGlobalSearchResults = _mergeSearchChatPresence(
        result.channelsGlobalSearchResults,
        cachedChats,
      );

      var localChats = <ChatModel>[];
      var localMessages = <MessageModel>[];
      var localTitleMatches = <List<MapEntry<int, int>>>[];
      var localMessageMatches = <List<MapEntry<int, int>>>[];

      if (localSearchEnabled) {
        final localResult = ref
            .read(homeLocalRepositoryProvider)
            .searchLocally(normalizedQuery, filterType);
        localChats = localResult.searchResultsChats;
        localMessages = localResult.searchResultsMessages;
        localTitleMatches = localResult.searchResultsChatTitleMatches;
        localMessageMatches = localResult.searchResultsChatMessagesMatches;
      }

      if (result.appError != null) {
        debugPrint('Zenora search error: ${result.appError}');
        state = state.copyWith(
          searchResults: <ChatModel>[],
          groupsGlobalSearchResults: <ChatModel>[],
          usersGlobalSearchResults: const [],
          channelsGlobalSearchResults: <ChatModel>[],
          localSearchResultsChats: localChats,
          localSearchResultsMessages: localMessages,
          localSearchResultsChatTitleMatches: localTitleMatches,
          localSearchResultsChatMessagesMatches: localMessageMatches,
          isSearchLoading: false,
          activeSearchQuery: normalizedQuery,
          hasMoreSearchResults: false,
        );
        return;
      }

      state = state.copyWith(
        localSearchResultsChats: localChats,
        localSearchResultsMessages: localMessages,
        localSearchResultsChatTitleMatches: localTitleMatches,
        localSearchResultsChatMessagesMatches: localMessageMatches,
        searchResults: searchResults,
        groupsGlobalSearchResults: groupsGlobalSearchResults,
        usersGlobalSearchResults: usersGlobalSearchResults,
        channelsGlobalSearchResults: channelsGlobalSearchResults,
        nextCursor: result.nextCursor,
        hasMoreSearchResults: result.hasMore,
        isSearchLoading: false,
        activeSearchQuery: normalizedQuery,
        activeSearchScope: searchSpace.join(','),
        activeSearchFilter: filterType,
      );
    } catch (error, stackTrace) {
      if (requestId != _searchRequestSequence) return;
      debugPrint('Zenora search exception: $error');
      debugPrint('$stackTrace');
      state = state.copyWith(
        searchResults: <ChatModel>[],
        groupsGlobalSearchResults: <ChatModel>[],
        usersGlobalSearchResults: const [],
        channelsGlobalSearchResults: <ChatModel>[],
        localSearchResultsChats: <ChatModel>[],
        localSearchResultsMessages: <MessageModel>[],
        localSearchResultsChatTitleMatches: const [],
        localSearchResultsChatMessagesMatches: const [],
        isSearchLoading: false,
        hasMoreSearchResults: false,
      );
    }
  }


  String _chatSearchIdentity(ChatModel chat) {
    final roomId = chat.id ?? '';
    // Message hits may legitimately contain several different messages from
    // the same room. Keep those rows distinct while de-duplicating repeated
    // pages; ordinary chat/room results are unique by type and room id.
    if (chat.messages.isNotEmpty) {
      final messageId = chat.messages.first.id ?? '';
      if (messageId.isNotEmpty) return 'message:$roomId:$messageId';
    }
    return 'chat:${chat.type}:$roomId';
  }

  List<ChatModel> _mergeUniqueChats(
    List<ChatModel> existing,
    List<ChatModel> incoming,
  ) {
    final merged = <ChatModel>[];
    final seen = <String>{};
    for (final chat in [...existing, ...incoming]) {
      final identity = _chatSearchIdentity(chat);
      if (identity == 'chat::' || seen.add(identity)) merged.add(chat);
    }
    return merged;
  }

  List<UserModel> _mergeUniqueUsers(
    List<UserModel> existing,
    List<UserModel> incoming,
  ) {
    final merged = <UserModel>[];
    final seen = <String>{};
    for (final user in [...existing, ...incoming]) {
      final id = user.id?.trim() ?? '';
      if (id.isEmpty || seen.add(id)) merged.add(user);
    }
    return merged;
  }

  Future<void> loadMoreSearchResults() async {
    final current = state;
    final cursor = current.nextCursor;
    if (current.isSearchLoading ||
        !current.hasMoreSearchResults ||
        cursor == null ||
        cursor.isEmpty ||
        current.activeSearchQuery.isEmpty) {
      return;
    }

    final requestId = _searchRequestSequence;
    state = state.copyWith(isSearchLoading: true);
    try {
      final result = await ref.read(homeRemoteRepositoryProvider).searchRequest(
        current.activeSearchQuery,
        current.activeSearchScope.split(','),
        current.activeSearchFilter,
        true,
        cursor: cursor,
      );
      if (requestId != _searchRequestSequence) return;
      if (result.appError != null) {
        state = state.copyWith(isSearchLoading: false);
        return;
      }

      final chatNotifier = ref.read(chatsViewModelProvider.notifier);
      final cachedChats = ref.read(chatsViewModelProvider);
      final cachedUsers = chatNotifier.getOtherUsers();
      final nextSearchResults =
          _mergeSearchChatPresence(result.searchResults, cachedChats);
      final nextGroupResults =
          _mergeSearchChatPresence(result.groupsGlobalSearchResults, cachedChats);
      final nextUserResults =
          _mergeSearchUserPresence(result.usersGlobalSearchResults, cachedUsers);
      final nextChannelResults =
          _mergeSearchChatPresence(result.channelsGlobalSearchResults, cachedChats);

      // A broken or stale cursor must not let an infinite-scroll listener
      // request the same page forever.
      final cursorAdvanced = result.nextCursor != null &&
          result.nextCursor!.isNotEmpty &&
          result.nextCursor != cursor;
      state = state.copyWith(
        searchResults: _mergeUniqueChats(current.searchResults, nextSearchResults),
        groupsGlobalSearchResults: _mergeUniqueChats(
          current.groupsGlobalSearchResults,
          nextGroupResults,
        ),
        usersGlobalSearchResults: _mergeUniqueUsers(
          current.usersGlobalSearchResults,
          nextUserResults,
        ),
        channelsGlobalSearchResults: _mergeUniqueChats(
          current.channelsGlobalSearchResults,
          nextChannelResults,
        ),
        nextCursor: result.nextCursor,
        hasMoreSearchResults: result.hasMore && cursorAdvanced,
        isSearchLoading: false,
      );
    } catch (error) {
      if (requestId == _searchRequestSequence) {
        state = state.copyWith(isSearchLoading: false);
      }
      debugPrint('Zenora search pagination deferred: $error');
    }
  }

  /// Keep the legacy suggestion hook non-destructive for existing callers.
  Future<void> fetchMediaSuggestions(List<String> searchSpace) async {
    final repository = ref.read(homeRemoteRepositoryProvider);
    try {
      final media = await repository.getMediaSuggestion(searchSpace);
      if (media != null) state = state.copyWith(mediaSuggestions: media);
    } catch (error) {
      debugPrint('Media suggestions refresh deferred: $error');
    }
  }
}
