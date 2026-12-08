import 'package:flutter/cupertino.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/home/models/home_state.dart';
import 'package:telware_cross_platform/features/home/repository/home_local_repository.dart';
import 'package:telware_cross_platform/features/home/repository/home_remote_repository.dart';

part 'home_view_model.g.dart';

@Riverpod(keepAlive: true)
class HomeViewModel extends _$HomeViewModel {
  int _searchRequestSequence = 0;

  @override
  HomeState build() => HomeState();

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
        searchResults: result.searchResults,
        groupsGlobalSearchResults: result.groupsGlobalSearchResults,
        usersGlobalSearchResults: result.usersGlobalSearchResults,
        channelsGlobalSearchResults: result.channelsGlobalSearchResults,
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


  Future<void> loadMoreSearchResults() async {
    final current = state;
    if (current.isSearchLoading || !current.hasMoreSearchResults || current.nextCursor == null || current.activeSearchQuery.isEmpty) return;
    final requestId = _searchRequestSequence;
    state = state.copyWith(isSearchLoading: true);
    try {
      final result = await ref.read(homeRemoteRepositoryProvider).searchRequest(
        current.activeSearchQuery, current.activeSearchScope.split(','), current.activeSearchFilter, true,
        cursor: current.nextCursor,
      );
      if (requestId != _searchRequestSequence) return;
      if (result.appError != null) { state = state.copyWith(isSearchLoading: false); return; }
      state = state.copyWith(
        searchResults: [...current.searchResults, ...result.searchResults],
        groupsGlobalSearchResults: [...current.groupsGlobalSearchResults, ...result.groupsGlobalSearchResults],
        usersGlobalSearchResults: [...current.usersGlobalSearchResults, ...result.usersGlobalSearchResults],
        channelsGlobalSearchResults: [...current.channelsGlobalSearchResults, ...result.channelsGlobalSearchResults],
        nextCursor: result.nextCursor, hasMoreSearchResults: result.hasMore, isSearchLoading: false,
      );
    } catch (error) {
      if (requestId == _searchRequestSequence) state = state.copyWith(isSearchLoading: false);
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
