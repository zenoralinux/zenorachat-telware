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
    try {
      final result = await repository.searchRequest(
        normalizedQuery,
        List<String>.from(searchSpace)..remove('chats'),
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
      );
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
