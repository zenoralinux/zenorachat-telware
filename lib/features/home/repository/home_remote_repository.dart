import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:telware_cross_platform/core/constants/server_constants.dart';
import 'package:telware_cross_platform/core/providers/token_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:telware_cross_platform/core/models/app_error.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/utils/presence_status_label.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';

part 'home_remote_repository.g.dart';

@Riverpod(keepAlive: true)
HomeRemoteRepository homeRemoteRepository(HomeRemoteRepositoryRef ref) {
  return HomeRemoteRepository(ref: ref);
}

class HomeRemoteRepository {
  final ZenoraApiClient _api = ZenoraApiClient.instance;
  final Dio _legacyDio = Dio(CHAT_BASE_OPTIONS);
  final ProviderRef<HomeRemoteRepository> _ref;

  HomeRemoteRepository({required ProviderRef<HomeRemoteRepository> ref})
      : _ref = ref;

  Future<String?> _getSessionId() async => _ref.read(tokenProvider);

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  String _string(dynamic value, [String fallback = '']) =>
      value == null ? fallback : value.toString();

  DateTime _date(dynamic value) {
    final parsed = DateTime.tryParse(_string(value));
    return parsed ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }

  ChatModel _room(Map<String, dynamic> row, {List<MessageModel>? messages}) {
    final rawType = _string(row['type'], 'group').toLowerCase();
    final otherUserId = _string(row['other_user_id']);
    final isPrivateRoom =
        rawType == 'dm' || rawType == 'private' || rawType == 'saved';
    final avatarPath = <dynamic>[
      row['room_avatar_path'],
      row['avatar_url'],
      row['photo'],
    ].map((value) => _string(value).trim()).firstWhere(
          (value) => value.isNotEmpty,
          orElse: () => '',
        );
    final avatarUrl = _api.avatarThumbnailUrl(avatarPath);
    final accessValue = row['can_access_messages'] ?? row['is_member'];
    final canAccessMessages = accessValue == true ||
        accessValue == 1 ||
        accessValue?.toString().trim().toLowerCase() == '1' ||
        accessValue?.toString().trim().toLowerCase() == 'true';
    return ChatModel(
      // The numeric room ID is required by messages_fetch.php. room_chat_id
      // is a public handle and must never be used as the native room ID.
      id: _string(
        row['room_id'] ?? row['id'] ?? row['chat_id'] ?? row['room_chat_id'],
      ),
      title: _string(row['name'] ?? row['title'], 'Chat'),
      userIds: isPrivateRoom &&
              otherUserId.isNotEmpty &&
              otherUserId != '0'
          ? <String>[otherUserId]
          : <String>[],
      type: rawType == 'channel'
          ? ChatType.channel
          : isPrivateRoom
              ? ChatType.private
              : ChatType.group,
      messages: messages ?? <MessageModel>[],
      photo: avatarUrl.isEmpty ? null : avatarUrl,
      memberCount: int.tryParse(_string(row['member_count'])) ?? 0,
      isVerified: row['is_verified'] == true || row['is_verified'] == 1,
      canSendMessages: row['can_send_messages'] != false,
      canAccessMessages: canAccessMessages,
    );
  }

  UserModel _user(Map<String, dynamic> row) {
    final display = _string(row['display_name'] ?? row['username'], 'User');
    final names = display.split(RegExp(r'\s+'));
    final isOnline = row['is_online'] == true ||
        row['is_online'] == 1 ||
        row['is_online']?.toString() == '1';
    return UserModel(
      id: _string(row['id'] ?? row['user_id']),
      username: _string(row['username'], display),
      screenFirstName: _string(row['first_name'], names.first),
      screenLastName: _string(row['last_name'],
          names.length > 1 ? names.skip(1).join(' ') : ''),
      email: '',
      photo: _api.avatarThumbnailUrl(row['avatar_path']).isEmpty
          ? null
          : _api.avatarThumbnailUrl(row['avatar_path']),
      status: isOnline ? 'online' : 'offline',
      lastSeenAt: parseLastSeenAt(row['last_seen_unix'], value: row['last_seen_at']),
      accountStatus: _string(row['account_status'], 'active'),
      bio: _string(row['bio']),
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: _string(row['phone']),
    );
  }

  MessageModel _message(Map<String, dynamic> row) {
    final kind = _string(row['media_kind'] ?? row['type'], 'text').toLowerCase();
    final body = _string(row['body'] ?? row['content']);
    final contentType = MessageContentType.getType(kind);
    final content = createMessageContent(
      contentType: contentType,
      text: body,
      fileName: _string(row['original_name'] ?? row['stored_name']),
      mediaUrl: _api.mediaDownloadUrl(row['stored_name']),
    );
    final senderDisplayName = _string(row['display_name']).trim();
    final senderUsername = _string(row['username']).trim();
    final senderAvatarPath = _string(row['avatar_path']).trim();
    final senderType = _string(row['sender_type']).trim();
    final senderRoomId = _string(
      row['sender_room_id'] ?? row['channel_source_room'],
    ).trim();

    return MessageModel(
      id: _string(row['id']),
      senderId: _string(row['user_id'] ?? row['sender_id'], '0'),
      // Search-only sender data is already hydrated by api/search.php.
      // Keep it on this transient message instead of resolving /users/{id}
      // again from the global search result tile.
      searchSenderDisplayName:
          senderDisplayName.isEmpty ? null : senderDisplayName,
      searchSenderUsername: senderUsername.isEmpty ? null : senderUsername,
      searchSenderAvatarUrl: senderAvatarPath.isEmpty
          ? null
          : _api.avatarThumbnailUrl(senderAvatarPath),
      searchSenderType: senderType.isEmpty ? null : senderType,
      searchSenderRoomId: senderRoomId.isEmpty ? null : senderRoomId,
      messageType: MessageType.normal,
      messageContentType: contentType,
      content: content ?? TextContent(body),
      timestamp: _date(row['created_at']),
      isPinned: row['is_pinned'] == true || row['is_pinned'] == 1,
      isEdited: row['is_edited'] == true || row['is_edited'] == 1,
      isAnnouncement: row['is_announcement'] == true ||
          row['is_announcement'] == 1,
      userStates: <String, MessageState>{},
    );
  }



  /// Searches message history in one room using the same authenticated
  /// search.php endpoint as Zenora Web and the global Telware search.
  Future<({
    List<MessageModel> messages,
    int totalCount,
    String? nextCursor,
    bool hasMore,
  })> searchRoomMessages({
    required int roomId,
    required String query,
    String scope = 'messages',
    int? senderId,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    if (roomId <= 0) {
      throw ArgumentError.value(roomId, 'roomId', 'A positive room ID is required.');
    }

    const supportedScopes = <String>{
      'messages', 'media', 'links', 'files', 'music', 'voice',
    };
    final normalizedScope =
        supportedScopes.contains(scope) ? scope : 'messages';
    String dateValue(DateTime value) => value.toIso8601String().substring(0, 10);

    final response = await _api.dio.get(
      'search.php',
      queryParameters: <String, dynamic>{
        'q': query.trim(),
        'scope': normalizedScope,
        'room_id': roomId,
        'limit': 25,
        if (senderId != null && senderId > 0) 'sender_id': senderId,
        if (dateFrom != null) 'date_from': dateValue(dateFrom),
        if (dateTo != null) 'date_to': dateValue(dateTo),
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
      cancelToken: cancelToken,
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );

    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw StateError(_string(payload['error'], 'Zenora message search failed.'));
    }

    final result = _map(payload['results']);
    final rawMessages = result['messages'];
    final messages = rawMessages is List
        ? rawMessages
            .whereType<Map>()
            .map((row) => _message(_map(row)))
            .toList(growable: false)
        : const <MessageModel>[];
    final pagination = _map(payload['pagination']);
    final rawCursor = pagination['next_cursor'];
    final nextCursor = rawCursor == null || rawCursor.toString().trim().isEmpty
        ? null
        : rawCursor.toString().trim();

    return (
      messages: messages,
      totalCount: int.tryParse(_string(payload['total_count'])) ?? messages.length,
      nextCursor: nextCursor,
      hasMore: pagination['has_more'] == true || pagination['has_more'] == 1,
    );
  }

  /// Loads the full sender directory for the active room. The API deliberately
  /// serves this separately from message pages so the result query stays small.
  Future<List<Map<String, dynamic>>> fetchRoomSearchSenders(
    int roomId, {
    CancelToken? cancelToken,
  }) async {
    if (roomId <= 0) {
      throw ArgumentError.value(roomId, 'roomId', 'A positive room ID is required.');
    }
    final response = await _api.dio.get(
      'search.php',
      queryParameters: <String, dynamic>{
        'q': '',
        'scope': 'messages',
        'room_id': roomId,
        'limit': 1,
        'include_senders': 1,
      },
      cancelToken: cancelToken,
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw StateError(_string(payload['error'], 'Could not load chat senders.'));
    }
    final rawSenders = payload['senders'];
    if (rawSenders is! List) return <Map<String, dynamic>>[];
    return rawSenders
        .whereType<Map>()
        .map(_map)
        .where((sender) => (int.tryParse(_string(sender['user_id'])) ?? 0) > 0)
        .toList(growable: false);
  }

  Future<ChatModel> openDirectChat({
    required String currentUserId,
    required UserModel otherUser,
  }) async {
    final otherUserId = otherUser.id?.trim() ?? '';
    if (currentUserId.trim().isEmpty ||
        otherUserId.isEmpty ||
        int.tryParse(otherUserId) == null) {
      throw StateError('شناسهٔ کاربر برای شروع گفتگو معتبر نیست.');
    }

    final csrf = await _api.getCsrfToken();
    final response = await _api.dio.post(
      'dm_open.php',
      data: FormData.fromMap(<String, dynamic>{
        'other_user_id': int.parse(otherUserId),
        'csrf': csrf,
      }),
      options: Options(
        headers: <String, String>{'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw StateError(
        _string(payload['error'], 'شروع گفتگوی خصوصی ناموفق بود.'),
      );
    }
    final roomId = _string(payload['room_id']).trim();
    if (roomId.isEmpty || int.tryParse(roomId) == null) {
      throw StateError('سرور شناسهٔ گفتگوی خصوصی را برنگرداند.');
    }

    final displayName =
        '${otherUser.screenFirstName} ${otherUser.screenLastName}'.trim();
    final title = displayName.isNotEmpty
        ? displayName
        : (otherUser.username.isNotEmpty ? otherUser.username : 'گفتگوی خصوصی');
    return ChatModel(
      id: roomId,
      title: title,
      userIds: <String>[currentUserId, otherUserId],
      type: ChatType.private,
      messages: <MessageModel>[],
      photo: otherUser.photo,
      isOnline: otherUser.status.toLowerCase() == 'online',
    );
  }

  String _scope(List<String> searchSpace, String filterType) {
    final filter = filterType.toLowerCase();
    if (filter == 'image,video' || filter == 'media') return 'media';
    if (filter == 'file' || filter == 'files') return 'files';
    if (filter == 'music') return 'music';
    if (filter == 'voice') return 'voice';
    if (searchSpace.contains('chats') &&
        searchSpace.contains('channels') &&
        searchSpace.contains('groups')) return 'all';
    if (searchSpace.contains('channels') || searchSpace.contains('groups')) {
      return 'rooms';
    }
    if (searchSpace.contains('people') || searchSpace.contains('users')) {
      return 'people';
    }
    if (searchSpace.contains('chats') && searchSpace.length == 1) return 'chats';
    return 'all';
  }

  Future<({
    AppError? appError,
    List<ChatModel> searchResults,
    List<ChatModel> groupsGlobalSearchResults,
    List<UserModel> usersGlobalSearchResults,
    List<ChatModel> channelsGlobalSearchResults,
    String? nextCursor,
    bool hasMore,
  })> searchRequest(
    String query,
    List<String> searchSpace,
    String filterType,
    bool isGlobalSearch, {
    String? cursor,
  }) async {
    final messages = <ChatModel>[];
    final groups = <ChatModel>[];
    final users = <UserModel>[];
    final channels = <ChatModel>[];
    try {
      final scope = _scope(searchSpace, filterType);
      final response = await _api.dio.get(
        'search.php',
        queryParameters: <String, dynamic>{
          'q': query.trim(),
          'scope': scope,
          'limit': 20,
          // include_senders is only for room-scoped sender directories. The
          // Zenora API skips the message-row query when this flag is enabled,
          // so global All/Chats/Media searches must not send it.
          if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
        },
      );
      final payload = _map(response.data);
      if (payload['ok'] != true) {
        throw StateError(_string(payload['error'], 'Zenora search failed'));
      }
      final result = _map(payload['results']);
      final pagination = _map(payload['pagination']);
      if (cursor == null || scope == 'people') {
        for (final item in (result['users'] is List ? result['users'] as List : const [])) {
          users.add(_user(_map(item)));
        }
      }
      if (cursor == null || scope == 'rooms') {
        for (final item in (result['rooms'] is List ? result['rooms'] as List : const [])) {
        final row = _map(item);
        // In the rooms scope avatar_path is the room image. Message-search
        // rows use a separate room_avatar_path because avatar_path is sender.
        row['room_avatar_path'] ??= row['avatar_path'];
        final room = _room(row);
        if (room.type == ChatType.channel) {
          channels.add(room);
        } else if (searchSpace.contains('groups')) {
          groups.add(room);
        }
        }
      }
      if (cursor == null || scope == 'chats') {
        for (final item in (result['chats'] is List ? result['chats'] as List : const [])) {
        final row = _map(item);
        final avatarUrl = _api.avatarThumbnailUrl(row['avatar_path']);
        final otherUserId = _string(row['other_user_id']);
        messages.add(ChatModel(
          // Search returns both the numeric DM room id (id) and the peer's
          // public chat handle (chat_id). Native history requires the room id.
          id: _string(row['id'] ?? row['chat_id']),
          title: _string(row['title'] ?? row['name'], 'Chat'),
          userIds: otherUserId.isNotEmpty && otherUserId != '0'
              ? <String>[otherUserId]
              : <String>[],
          type: ChatType.private,
          messages: <MessageModel>[],
          photo: avatarUrl.isEmpty ? null : avatarUrl,
        ));
        }
      }
      for (final item in (result['messages'] is List ? result['messages'] as List : const [])) {
        final row = _map(item);
        final message = _message(row);
        final room = <String, dynamic>{
          // Global message search returns the numeric room ID used by
          // messages_fetch.php and the native conversation cache.
          'id': row['room_id'],
          'room_id': row['room_id'],
          'name': row['room_name'] ?? row['chat_name'],
          'type': row['room_type'] ?? 'group',
          'room_avatar_path': row['room_avatar_path'],
          'other_user_id': row['other_user_id'],
          'is_verified': row['is_verified'],
          // Message hits are returned only after the API authorizes access.
          'can_access_messages': true,
        };
        messages.add(_room(room, messages: <MessageModel>[message]));
      }
      return (
        appError: null,
        searchResults: messages,
        groupsGlobalSearchResults: groups,
        usersGlobalSearchResults: users,
        channelsGlobalSearchResults: channels,
        nextCursor: _string(pagination['next_cursor']).isEmpty ? null : _string(pagination['next_cursor']),
        hasMore: pagination['has_more'] == true || pagination['has_more'] == 1,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora global search failed: $error');
      debugPrint('$stackTrace');
      return (
        appError: AppError('Failed to fetch Zenora search results', code: 500),
        searchResults: <ChatModel>[],
        groupsGlobalSearchResults: <ChatModel>[],
        usersGlobalSearchResults: <UserModel>[],
        channelsGlobalSearchResults: <ChatModel>[],
        nextCursor: null,
        hasMore: false,
      );
    }
  }

  /// Legacy media suggestions remain available for screens that still use them.
  /// Global search itself is served exclusively by api/search.php.
  Future<List<MessageContent>?> getMediaSuggestion(List<String> searchSpace) async {
    try {
      final sessionId = await _getSessionId();
      final response = await _legacyDio.get(
        '/media/suggestions',
        queryParameters: <String, dynamic>{'searchSpace': searchSpace},
        options: Options(headers: {'X-Session-Token': sessionId}),
      );
      final payload = _map(response.data);
      final data = _map(payload['data']);
      final suggestions = data['suggestions'];
      if (suggestions is! List) return <MessageContent>[];
      return suggestions.map((item) {
        final row = _map(item);
        return createMessageContent(
          contentType: MessageContentType.getType(_string(row['type'])),
          mediaUrl: _string(row['url']),
        );
      }).whereType<MessageContent>().toList(growable: false);
    } catch (error) {
      debugPrint('Legacy media suggestions request failed: $error');
      return null;
    }
  }
}
