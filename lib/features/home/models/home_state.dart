import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

class HomeState {
  final List<ChatModel> searchResults;
  final List<ChatModel> localSearchResultsChats;
  final List<MessageModel> localSearchResultsMessages;
  final List<List<MapEntry<int, int>>> localSearchResultsChatTitleMatches;
  final List<List<MapEntry<int, int>>> localSearchResultsChatMessagesMatches;
  final List<ChatModel> groupsGlobalSearchResults;
  final List<UserModel> usersGlobalSearchResults;
  final List<ChatModel> channelsGlobalSearchResults;
  final List<MessageContent> mediaSuggestions;
  final String? nextCursor;
  final bool hasMoreSearchResults;
  final bool isSearchLoading;
  final String activeSearchQuery;
  final String activeSearchScope;
  final String activeSearchFilter;

  HomeState({
    this.searchResults = const [],
    this.localSearchResultsChats = const [],
    this.localSearchResultsMessages = const [],
    this.localSearchResultsChatTitleMatches = const [],
    this.localSearchResultsChatMessagesMatches = const [],
    this.groupsGlobalSearchResults = const [],
    this.usersGlobalSearchResults = const [],
    this.channelsGlobalSearchResults = const [],
    this.mediaSuggestions = const [],
    this.nextCursor,
    this.hasMoreSearchResults = false,
    this.isSearchLoading = false,
    this.activeSearchQuery = '',
    this.activeSearchScope = 'all',
    this.activeSearchFilter = 'text',
  });

  HomeState copyWith({
    List<ChatModel>? searchResults,
    List<ChatModel>? localSearchResultsChats,
    List<MessageModel>? localSearchResultsMessages,
    List<List<MapEntry<int, int>>>? localSearchResultsChatTitleMatches,
    List<List<MapEntry<int, int>>>? localSearchResultsChatMessagesMatches,
    List<ChatModel>? groupsGlobalSearchResults,
    List<UserModel>? usersGlobalSearchResults,
    List<ChatModel>? channelsGlobalSearchResults,
    List<MessageContent>? mediaSuggestions,
    String? nextCursor,
    bool? hasMoreSearchResults,
    bool? isSearchLoading,
    String? activeSearchQuery,
    String? activeSearchScope,
    String? activeSearchFilter,
  }) {
    return HomeState(
      searchResults: searchResults ?? this.searchResults,
      localSearchResultsChats:
          localSearchResultsChats ?? this.localSearchResultsChats,
      localSearchResultsMessages:
          localSearchResultsMessages ?? this.localSearchResultsMessages,
      localSearchResultsChatTitleMatches: localSearchResultsChatTitleMatches ??
          this.localSearchResultsChatTitleMatches,
      localSearchResultsChatMessagesMatches:
          localSearchResultsChatMessagesMatches ??
              this.localSearchResultsChatMessagesMatches,
      groupsGlobalSearchResults:
          groupsGlobalSearchResults ?? this.groupsGlobalSearchResults,
      usersGlobalSearchResults:
          usersGlobalSearchResults ?? this.usersGlobalSearchResults,
      channelsGlobalSearchResults:
          channelsGlobalSearchResults ?? this.channelsGlobalSearchResults,
      mediaSuggestions: mediaSuggestions ?? this.mediaSuggestions,
      nextCursor: nextCursor ?? this.nextCursor,
      hasMoreSearchResults: hasMoreSearchResults ?? this.hasMoreSearchResults,
      isSearchLoading: isSearchLoading ?? this.isSearchLoading,
      activeSearchQuery: activeSearchQuery ?? this.activeSearchQuery,
      activeSearchScope: activeSearchScope ?? this.activeSearchScope,
      activeSearchFilter: activeSearchFilter ?? this.activeSearchFilter,
    );
  }
}
