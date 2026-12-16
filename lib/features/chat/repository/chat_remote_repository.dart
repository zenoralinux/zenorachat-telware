import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:telware_cross_platform/core/models/app_error.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/stories/utils/utils_functions.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/services/encryption_service.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_chat_list_preview_mapper.dart';

class ChatRemoteRepository {
  final Dio _dio;
  final Map<String, Uint8List> _roomListAvatarCache = <String, Uint8List>{};

  ChatRemoteRepository({required Dio dio}) : _dio = dio;

  List<MessageReaction> _parseReactions(
    dynamic value, {
    bool hideAvatars = false,
  }) {
    if (value is! List) return const <MessageReaction>[];
    final grouped = <String, MessageReaction>{};
    for (final item in value) {
      if (item is! Map) continue;
      final parsed = MessageReaction.fromMap(
        item.map((key, entry) => MapEntry(key.toString(), entry)),
      );
      final reaction = hideAvatars
          ? MessageReaction(
              emoji: parsed.emoji,
              count: parsed.count,
              reacted: parsed.reacted,
            )
          : parsed;
      if (reaction.emoji.isEmpty || reaction.count <= 0) continue;
      final previous = grouped[reaction.emoji];
      if (previous == null) {
        grouped[reaction.emoji] = reaction;
      } else {
        final seenAvatarIds = <int>{};
        final avatars = <MessageReactionAvatar>[
          ...previous.avatars,
          ...reaction.avatars,
        ].where((avatar) => seenAvatarIds.add(avatar.userId))
            .take(3)
            .toList(growable: false);
        grouped[reaction.emoji] = MessageReaction(
          emoji: reaction.emoji,
          count: previous.count + reaction.count,
          reacted: previous.reacted || reaction.reacted,
          avatars: avatars,
        );
      }
    }
    return MessageReaction.sortedForDisplay(grouped.values);
  }

  Future<List<MessageReaction>> toggleMessageReaction({
    required int messageId,
    required String emoji,
    bool hideAvatars = false,
  }) async {
    final payload = await ZenoraApiClient.instance.toggleMessageReaction(
      messageId: messageId,
      emoji: emoji,
    );
    return _parseReactions(
      payload['reactions'],
      hideAvatars: hideAvatars,
    );
  }

  Future<Map<String, dynamic>> fetchMessageReactionDetails({
    required int messageId,
    String emoji = '',
    int limit = 30,
    String? cursor,
  }) {
    return ZenoraApiClient.instance.fetchMessageReactionDetails(
      messageId: messageId,
      emoji: emoji,
      limit: limit,
      cursor: cursor,
    );
  }

  Future<
      ({
        AppError? appError,
        List<ChatModel> chats,
        Map<String, UserModel> users,
        List<Map<String, dynamic>> unreadMsgsQuery,
      })> getUserChats(String sessionId, String userID, bool isAdmin) async {
    // All account roles use the same user-scoped Zenora snapshot. The API
    // itself applies room membership and admin visibility rules.
    try {
      final client = ZenoraApiClient.instance;
      final payload = await client.fetchRooms();
      final me = _asMap(payload['me']);
      final currentUserId = (me['id'] ?? userID).toString();

      final users = <String, UserModel>{};
      final rooms = <ChatModel>[];
      final dmRoomRows = _asList(payload['dm_rooms']);
      final dmRoomIds = dmRoomRows
          .map((entry) => _asMap(entry)['id'].toString())
          .toSet();
      final roomRows = <dynamic>[
        ..._asList(payload['rooms']),
        ...dmRoomRows,
      ];

      for (final value in roomRows) {
        final row = _asMap(value);
        final id = (row['id'] ?? '').toString();
        if (id.isEmpty || id == '0') continue;

        final rawType = (row['type'] ?? '').toString().toLowerCase();
        final isDm = dmRoomIds.contains(id);
        final isSaved = rawType == 'saved';
        final chatType = isDm || isSaved
            ? ChatType.private
            : ChatType.getType(rawType);

        // A DM row includes the other account's identity. Group/channel rows
        // include the identity of the last-message sender; that is enough to
        // render the existing chat-list tile without calling Telware servers.
        if (isDm && !isSaved) {
          final peerId = (row['other_user_id'] ?? '').toString();
          if (peerId.isNotEmpty && peerId != '0') {
            users[peerId] = _zenoraUser(
              id: peerId,
              username: (row['other_username'] ?? '').toString(),
              displayName: (row['contact_name'] ?? row['other_display_name'] ?? '').toString(),
              avatar: (row['avatar_url'] ?? row['other_avatar_path'] ?? '').toString(),
              isOnline: _asBool(row['is_online']) &&
                  _asBool(payload['presence_enabled'], fallback: true),
              status: _presenceStatus(
                lastSeenAt: row['other_last_seen_at'] ?? row['last_seen_at'],
                isOnline: _asBool(row['is_online']),
                presenceVisible: _asBool(row['presence_visible']),
                presenceEnabled: _asBool(payload['presence_enabled'], fallback: true),
              ),
              client: client,
            );
          }
        }

        final senderId = (row['last_message_sender_user_id'] ?? '').toString();
        if (senderId.isNotEmpty && senderId != '0' && senderId != currentUserId &&
            !users.containsKey(senderId)) {
          users[senderId] = _zenoraUser(
            id: senderId,
            username: (row['last_message_sender_username'] ?? '').toString(),
            displayName: (row['last_message_sender_display_name'] ?? '').toString(),
            avatar: (row['last_message_sender_avatar_url'] ??
                    row['last_message_sender_avatar'] ??
                    '').toString(),
            isOnline: false,
            client: client,
          );
        }

        final peerId = (row['other_user_id'] ?? '').toString();
        final List<String> userIds = isDm && !isSaved && peerId.isNotEmpty
            ? <String>[currentUserId, peerId]
            : <String>[currentUserId];

        final name = isSaved
            ? 'Saved Messages'
            : (row['name'] ?? '').toString().trim();
        final title = name.isNotEmpty
            ? name
            : (row['other_display_name'] ?? row['other_username'] ?? 'Chat').toString();

        final rawAvatar = (row['avatar_url'] ?? row['avatar_path'] ?? '').toString();
        final avatarUrl = client.resolvePublicUrl(rawAvatar);
        final lastMessage = _zenoraLastMessage(row, currentUserId, client);
        final permissions = _asMap(row['chat_permissions']);
        final myPermissions = _asMap(row['my_permissions']);
        final allowMessages = _asBool(
          row['allow_messages'] ?? permissions['allow_messages'],
          fallback: true,
        );
        final isRoomSuper = _asBool(myPermissions['is_super']);
        final isRoomAdmin = _asBool(myPermissions['is_room_admin']);
        final canPostChannelMessages =
            _asBool(myPermissions['can_post_messages']);
        // Match message_send.php: channels require super/owner or explicit
        // can_post_messages; groups may bypass allow_messages as room admins.
        final canSendMessages = chatType == ChatType.channel
            ? (isRoomSuper || canPostChannelMessages)
            : chatType == ChatType.group
                ? (allowMessages || isRoomSuper || isRoomAdmin)
                : true;
        final muteUntilSeconds = _asInt(row['mute_until']);

        final chat = ChatModel(
          id: id,
          title: title,
          userIds: userIds,
          admins: <String>[],
          creators: <String>[],
          photo: avatarUrl.isEmpty ? null : avatarUrl,
          type: chatType,
          isSavedMessages: isSaved,
          isOwner: (chatType == ChatType.group || chatType == ChatType.channel) &&
              _asInt(row['owner_user_id']) > 0 &&
              _asInt(row['owner_user_id']) == _asInt(currentUserId),
          description: (row['bio'] ?? row['room_bio'] ?? '').toString(),
          lastMessageTimestamp: lastMessage?.timestamp,
          isArchived: _asBool(row['is_archived']),
          isMuted: _asBool(row['is_muted']),
          draft: (row['draft'] ?? '').toString().isEmpty
              ? null
              : (row['draft'] ?? '').toString(),
          isMentioned: _asInt(row['unread_mentions']) > 0 ||
              _asInt(row['unread_replies']) > 0,
          unreadMentionsCount: _asInt(row['unread_mentions']),
          unreadRepliesCount: _asInt(row['unread_replies']),
          unreadReactionCount: _asInt(row['unread_reaction_mentions']),
          messages: lastMessage == null ? <MessageModel>[] : <MessageModel>[lastMessage],
          muteUntil: muteUntilSeconds > 0
              ? DateTime.fromMillisecondsSinceEpoch(muteUntilSeconds * 1000)
              : null,
          messagingPermission: allowMessages,
          canSendMessages: canSendMessages,
          encryptionKey: null,
          initializationVector: null,
          isFiltered: false,
          downloadingPermission: _asBool(
            myPermissions['can_download'],
            fallback: true,
          ),
          createdAt: _asDate(row['created_at']),
          unreadMessagesCount: _asInt(row['unread_count']),
          isPinned: _asBool(row['is_pinned']),
          pinOrder: _asInt(row['pin_order']),
          isMarkedUnread: _asBool(row['is_marked_unread']),
          isOnline: _asBool(row['is_online']),
          lastSeenAt: _firstNonEmpty(<dynamic>[
            row['other_last_seen_at'],
            row['last_seen_at'],
          ]),
          otherLastReadId: _asInt(row['other_last_read_id']),
          presenceVisible: _asBool(row['presence_visible']),
          onlineRemainingSeconds: _asInt(row['online_remaining_seconds']),
          lastSeenUnix: _asInt(row['other_last_seen_unix']),
          onlineMemberCount: _asInt(row['online_member_count']),
          typingText: _chatListTypingText(row, isGroup: chatType == ChatType.group),
          lastReadId: _asInt(row['last_read_id']),
          lastMessageId: _asInt(row['last_message_id']),
          memberCount: _asInt(row['member_count']),
          isVerified: _asBool(row['is_verified']),
          blockedByMe: _asBool(row['blocked_by_me']),
          blockedMe: _asBool(row['blocked_me']),
        );

        rooms.add(chat);
      }

      await _loadRoomListAvatars(rooms, users.values);

      return (
        chats: rooms,
        users: users,
        appError: null,
        // Message history is intentionally a later phase. Do not send unread
        // room IDs to Telware's legacy message-history endpoint.
        unreadMsgsQuery: <Map<String, dynamic>>[],
      );
    } on ZenoraApiException catch (error) {
      return (
        chats: <ChatModel>[],
        users: <String, UserModel>{},
        appError: AppError(error.message, code: error.statusCode),
        unreadMsgsQuery: <Map<String, dynamic>>[],
      );
    } on DioException catch (error, stackTrace) {
      debugPrint('Zenora rooms request failed: ${error.message}');
      debugPrint(stackTrace.toString());
      return (
        chats: <ChatModel>[],
        users: <String, UserModel>{},
        appError: AppError(
          'Failed to load ZenoraChat conversations.',
          code: error.response?.statusCode ?? 500,
        ),
        unreadMsgsQuery: <Map<String, dynamic>>[],
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora rooms mapping failed: $error');
      debugPrint(stackTrace.toString());
      return (
        chats: <ChatModel>[],
        users: <String, UserModel>{},
        appError: AppError('Failed to map ZenoraChat conversations.', code: 500),
        unreadMsgsQuery: <Map<String, dynamic>>[],
      );
    }
  }

  UserModel _zenoraUser({
    required String id,
    required String username,
    required String displayName,
    required String avatar,
    required bool isOnline,
    String? status,
    required ZenoraApiClient client,
  }) {
    final resolvedName = displayName.trim().isNotEmpty
        ? displayName.trim()
        : (username.isNotEmpty ? username : 'ZenoraChat user');
    final photo = client.avatarThumbnailUrl(avatar);
    final user = UserModel(
      id: id,
      username: username.isEmpty ? resolvedName : username,
      screenFirstName: resolvedName,
      screenLastName: '',
      email: '',
      photo: photo.isEmpty ? null : photo,
      status: status ?? (isOnline ? 'online' : 'offline'),
      bio: '',
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: '',
      isAdmin: false,
    );
    return user;
  }


  String _presenceStatus({
    required dynamic lastSeenAt,
    required bool isOnline,
    required bool presenceVisible,
    bool presenceEnabled = true,
  }) {
    if (!presenceEnabled || !presenceVisible) return 'last seen a long time ago';
    if (isOnline) return 'online';
    final seen = DateTime.tryParse((lastSeenAt ?? '').toString().trim());
    if (seen == null) return 'last seen a long time ago';
    final age = DateTime.now().difference(seen.toLocal());
    if (age.isNegative || age.inSeconds < 60) return 'last seen just now';
    if (age.inMinutes < 60) return 'last seen ${age.inMinutes} minutes ago';
    if (age.inHours < 24) return 'last seen ${age.inHours} hours ago';
    if (age.inDays < 7) return 'last seen ${age.inDays} days ago';
    return 'last seen a long time ago';
  }

  Future<List<UserModel>> loadRoomParticipants({
    required String chatId,
    bool includePresence = true,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
    }
    final client = ZenoraApiClient.instance;
    final payload = await client.fetchParticipants(roomId: roomId);
    final presenceEnabled = _asBool(payload['presence_enabled'], fallback: true);
    final users = <UserModel>[];
    for (final value in _asList(payload['users'])) {
      final row = _asMap(value);
      final userId = (row['id'] ?? '').toString();
      if (userId.isEmpty || userId == '0') continue;
      final online = includePresence &&
          _asBool(row['is_online']) &&
          presenceEnabled;
      users.add(_zenoraUser(
        id: userId,
        username: (row['username'] ?? '').toString(),
        displayName: (row['display_name'] ?? '').toString(),
        avatar: (row['avatar_path'] ?? '').toString(),
        isOnline: online,
        status: _presenceStatus(
          lastSeenAt: row['last_seen_at'],
          isOnline: online,
          presenceVisible: presenceEnabled && includePresence,
          presenceEnabled: presenceEnabled && includePresence,
        ),
        client: client,
      ));
    }
    await _loadRoomListAvatars(<ChatModel>[], users);
    return users;
  }

  Future<void> _loadRoomListAvatars(
    List<ChatModel> chats,
    Iterable<UserModel> users,
  ) async {
    final tasks = <Future<void>>[];

    for (final chat in chats) {
      final url = chat.photo ?? '';
      if (url.isEmpty) continue;
      final cachedBytes = _roomListAvatarCache[url];
      if (cachedBytes != null) {
        chat.photoBytes = cachedBytes;
        continue;
      }
      tasks.add(() async {
        try {
          final bytes = await downloadImage(url);
          if (bytes != null) {
            _roomListAvatarCache[url] = bytes;
            chat.photoBytes = bytes;
          }
        } catch (error) {
          debugPrint('Zenora chat avatar download failed: $error');
        }
      }());
    }

    for (final user in users) {
      final url = user.photo ?? '';
      if (url.isEmpty) continue;
      final cachedBytes = _roomListAvatarCache[url];
      if (cachedBytes != null) {
        user.photoBytes = cachedBytes;
        continue;
      }
      tasks.add(() async {
        try {
          final bytes = await downloadImage(url);
          if (bytes != null) {
            _roomListAvatarCache[url] = bytes;
            user.photoBytes = bytes;
          }
        } catch (error) {
          debugPrint('Zenora user avatar download failed: $error');
        }
      }());
    }

    // Bound parallel requests so large dialog lists do not create an
    // unbounded burst of image downloads.
    for (var index = 0; index < tasks.length; index += 8) {
      await Future.wait(tasks.skip(index).take(8));
    }
  }

  MessageModel? _zenoraLastMessage(
    Map<String, dynamic> row,
    String currentUserId,
    ZenoraApiClient client,
  ) {
    return ZenoraChatListPreviewMapper.mapLastMessage(
      row,
      currentUserId: currentUserId,
      resolvePublicUrl: client.resolvePublicUrl,
      mediaDownloadUrlFromPublicUrl: client.mediaDownloadUrlFromPublicUrl,
    );
  }

  /// Normalizes the Web chat-list typing contract into the compact English
  /// status shown beside the latest-message preview. The server-provided
  /// typing_users array is authoritative; typing_text remains a legacy fallback.
  static String _chatListTypingText(
    Map<String, dynamic> row, {
    required bool isGroup,
  }) {
    final names = <String>[];
    final seen = <String>{};
    for (final value in _asList(row['typing_users'])) {
      final user = _asMap(value);
      final name = _firstNonEmpty(<dynamic>[
        user['display_name'],
        user['contact_name'],
        user['profile_display_name'],
        user['username'],
      ]);
      if (name.isNotEmpty && seen.add(name)) names.add(name);
    }

    if (!isGroup) {
      return names.isNotEmpty || (row['typing_text'] ?? '').toString().trim().isNotEmpty
          ? 'is typing...'
          : '';
    }
    if (names.length == 1) return '${names.first} is typing...';
    if (names.length == 2) return '${names[0]} and ${names[1]} are typing...';
    if (names.length > 2) {
      return '${names[0]}, ${names[1]} and ${names.length - 2} others are typing...';
    }

    final legacy = (row['typing_text'] ?? '').toString().trim();
    if (legacy.isEmpty) return '';
    final withoutSuffix = legacy.replaceFirst(RegExp(r'\\s*در حال نوشتن\\.\\.\\.    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  static List<dynamic> _asList(dynamic value) =>
      value is List ? value : <dynamic>[];

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  // MySQL DECIMAL media durations are often serialized as strings (e.g. "12.50").
  static int _asDurationSeconds(dynamic value) {
    if (value is num) return value.floor();
    return double.tryParse((value ?? '').toString())?.floor() ?? 0;
  }

  static bool _asBool(dynamic value, {bool fallback = false}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value.toString().toLowerCase();
    if (text == '1' || text == 'true' || text == 'yes') return true;
    if (text == '0' || text == 'false' || text == 'no' || text.isEmpty) return false;
    return fallback;
  }

  static DateTime? _asDate(dynamic value) {
    if (value == null || value.toString().isEmpty) return null;
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt() * 1000);
    }
    return DateTime.tryParse(value.toString());
  }

  static String _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Future<
      ({
        AppError? appError,
        List<ChatModel> chats,
        Map<String, UserModel> users,
        List<Map<String, dynamic>> unreadMsgsQuery,
      })> _getAllGroups(String sessionId, String userID) async {
    List<ChatModel> chats = [];

    try {
      final response = await _dio.get(
        '/users/all-groups',
        options: Options(headers: {'X-Session-Token': sessionId}),
      );

      final groupsData =
          response.data['data']['groupsAndChannels'] as List? ?? [];

      // Iterate through chats and map users
      for (var group in groupsData) {
        // todo(ahmed) make this list only for the normal members
        final members = (group['members'] as List)
            .map((member) => member['user'] as String)
            .toList();

        final admins = (group['members'] as List)
            .where((member) => member['Role'] == 'admin')
            .map((member) => member['user'] as String)
            .toList();

        final creators = (group['members'] as List)
            .where((member) => member['Role'] == 'creator')
            .map((member) => member['user'] as String)
            .toList();

        String chatTitle = 'Invalid Chat';

        bool messagingPermission = true;
        if (group['type'] == 'group') {
          chatTitle = group['name'] ?? 'Group Chat';
          messagingPermission = group['messagingPermission'];
        } else if (group['type'] == 'channel') {
          chatTitle = group['name'] ?? 'Channel';
          messagingPermission = group['messagingPermission'];
        } else {
          chatTitle = 'Error in chat';
        }

        // todo(ahmed): store the creators list as well as the isSeen, isDeleted attributes
        // should it be sent in the first place if it is deleted?
        final chatModel = ChatModel(
          id: group['id'],
          title: chatTitle,
          userIds: members,
          admins: admins,
          type: ChatType.getType(group['type']),
          messages: [],
          creators: creators,
          downloadingPermission: group['downloadingPermission'],
          isFiltered: group['isFilterd'],
          messagingPermission: messagingPermission,
          photo: group['picture'],
          createdAt: group['createdAt'] != null
              ? DateTime.parse(group['createdAt'])
              : DateTime.now(),
        );

        chats.add(chatModel);
      }

      return (
        chats: chats,
        users: <String, UserModel>{},
        appError: null,
        unreadMsgsQuery: <Map<String, dynamic>>[]
      );
    } catch (e, stackTrace) {
      debugPrint('!!! error in receiving the groups for admin');
      debugPrint(e.toString());
      debugPrint(stackTrace.toString());
      return (
        chats: <ChatModel>[],
        users: <String, UserModel>{},
        appError: AppError('Failed to fetch groups for admin', code: 500),
        unreadMsgsQuery: <Map<String, dynamic>>[],
      );
    }
  }

  MessageModel _createMsg({
    required Map<dynamic, dynamic> message,
    required String? encryptionKey,
    required String? initializationVector,
    required ChatType chatType,
    required bool isFiltered,
  }) {
    Map<String, MessageState> userStates = {};
    MessageContentType contentType =
        MessageContentType.getType(message['contentType'] ?? 'text');
    MessageContent? content;

    final Map<String, String> userStatesMap = message['userStates'] ?? {};

    for (var entry in userStatesMap.entries) {
      userStates[entry.key] = MessageState.getType(entry.value);
    }

    final encryptionService = EncryptionService.instance;

    String text = encryptionService.decrypt(
      chatType: chatType,
      msg: message['content'],
      encryptionKey: encryptionKey,
      initializationVector: initializationVector,
    );

    if (isFiltered && message['isAppropriate'] == false) {
      text = 'This message has inappropriate content.';
    }

    // TODO: needs to be modified to match the response fields
    content = createMessageContent(
      contentType: contentType,
      text: text,
      fileName: message['fileName'],
      mediaUrl: message['media'],
    );

    final threadMessages =
        (message['threadMessages'] as List).map((e) => e as String).toList();

    // the connumicationType attribute is extra
    return MessageModel(
      id: message['id'],
      senderId: message['senderId'],
      messageContentType: contentType,
      messageType: MessageType.getType(message['type'] ?? 'unknown'),
      content: content,
      timestamp: message['timestamp'] != null
          ? DateTime.parse(message['timestamp'])
          : DateTime.now(),
      userStates: userStates,
      isForward: message['isForward'] ?? false,
      isPinned: message['isPinned'] ?? false,
      isAnnouncement: message['isAnnouncement'],
      threadMessages: threadMessages,
      parentMessage: message['parentMessageId'],
      isAppropriate: message['isAppropriate'],
      isEdited: message['isEdited'],
    );
  }

  Future<
      ({
        AppError? appError,
        List<MessageModel> messages,
        Map<String, UserModel> users,
        List<Map<String, dynamic>> messageUpdates,
        bool hasMoreOlder,
        String? oldestMessageId,
        bool hasMoreNewer,
        String? newestMessageId,
      })> loadOldMsgs({
    required String sessionId,
    required String chatId,
    int count = 20,
    String pageMsgId = '',
    int? afterMessageId,
    int? aroundMessageId,
    bool includeEdits = false,
    bool includeDeleted = false,
    int? syncAfterSeconds,
    int? fromMessageId,
    int? toMessageId,
    required String encryptionKey,
    required String initializationVector,
    required ChatType chatType,
    required bool isFiltered,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final beforeMessageId = pageMsgId.trim().isEmpty ? null : int.tryParse(pageMsgId);
      if (pageMsgId.trim().isNotEmpty && (beforeMessageId == null || beforeMessageId <= 0)) {
        throw const ZenoraApiException('Invalid older-history cursor.', 422);
      }
      if (afterMessageId != null && afterMessageId < 0) {
        throw const ZenoraApiException('Invalid newer-history cursor.', 422);
      }
      final cursorCount = <int?>[
        beforeMessageId,
        afterMessageId,
        aroundMessageId,
      ].where((value) => value != null).length;
      if (cursorCount > 1 || (aroundMessageId != null && aroundMessageId <= 0)) {
        throw const ZenoraApiException('History cursors cannot be combined.', 422);
      }

      final client = ZenoraApiClient.instance;
      final payload = await client.fetchMessages(
        roomId: roomId,
        limit: count,
        beforeMessageId: beforeMessageId,
        afterMessageId: afterMessageId,
        aroundMessageId: aroundMessageId,
        includeEdits: includeEdits,
        includeDeleted: includeDeleted,
        syncAfterSeconds: syncAfterSeconds,
        fromMessageId: fromMessageId,
        toMessageId: toMessageId,
      );
      final rows = payload['messages'] as List<dynamic>;
      final senderUsers = <String, UserModel>{};
      final messages = <MessageModel>[];
      final messageUpdates = <Map<String, dynamic>>[];

      for (final value in rows) {
        final row = _asMap(value);
        final messageId = _asInt(row['id']);
        if (messageId <= 0) continue;
        if (_asBool(row['is_update_only'])) {
          final identitiesHidden = chatType == ChatType.channel ||
              _asBool(
                row['reaction_identities_hidden'] ?? row['is_channel_group_mirror'],
              );
          final update = <String, dynamic>{
            ...row,
            'reaction_identities_hidden': identitiesHidden,
          };

          // Update-only rows also carry edit/delete/read metadata. Only add
          // reaction_models when the server actually sent the reactions key;
          // an omitted key is not an authoritative empty reaction snapshot.
          if (row.containsKey('reactions')) {
            update['reaction_snapshot_available'] = true;
            update['reaction_models'] = _parseReactions(
              row['reactions'],
              hideAvatars: identitiesHidden,
            );
          }
          messageUpdates.add(update);
          continue;
        }
        final senderId = _asInt(row['user_id']);
        final senderKey = senderId.toString();
        if (senderId > 0 && senderKey != _asInt(payload['me_id']).toString()) {
          senderUsers[senderKey] = _zenoraUser(
            id: senderKey,
            username: (row['username'] ?? '').toString(),
            displayName: (row['display_name'] ?? '').toString(),
            avatar: (row['avatar_path'] ?? '').toString(),
            isOnline: false,
            client: client,
          );
        }

        final kind = normalizeZenoraMediaKind(row);
        final rawBody = (row['body'] ?? '').toString();
        final rawFileName = (row['original_name'] ?? '').toString();
        final mediaUrl = client.resolvePublicUrl(row['file_url']);
        final duration = _asDurationSeconds(row['media_duration'] ?? row['upload_media_duration']);
        late MessageContentType contentType;
        late MessageContent content;

        switch (kind) {
          case 'photo':
          case 'image':
          case 'album':
            contentType = MessageContentType.image;
            final rawMediaItems = row['media_items'] is List
                ? (row['media_items'] as List)
                : <dynamic>[row];
            final mediaItems = rawMediaItems.map((value) {
              final item = _asMap(value);
              final thumbnail = _firstNonEmpty(<dynamic>[
                item['thumbnail_url'],
                item['message_thumbnail_url'],
                item['chat_thumbnail_url'],
                item['preview_url'],
              ]);
              final itemMime = (item['mime'] ?? 'application/octet-stream').toString();
              return <String, dynamic>{
                'uploadId': _asInt(item['upload_id']),
                'fileName': (item['original_name'] ?? 'Media').toString(),
                'mime': itemMime,
                'mediaKind': normalizeZenoraMediaItemKind(item),
                'duration': _asDurationSeconds(item['media_duration']),
                'sizeBytes': _asInt(item['size_bytes']),
                'width': _asInt(item['image_width'] ?? item['media_width']),
                'height': _asInt(item['image_height'] ?? item['media_height']),
                'storedName': (item['stored_name'] ?? '').toString(),
                'fileUrl': client.resolvePublicUrl(item['file_url']),
                'thumbnailUrl': client.resolvePublicUrl(thumbnail),
                'downloadUrl': client.mediaDownloadUrl(item['stored_name']),
                'filePath': '',
              };
            }).toList();
            final firstMedia = mediaItems.isNotEmpty ? mediaItems.first : <String, dynamic>{};
            content = ImageContent(
              mediaUrl: mediaUrl.isNotEmpty ? mediaUrl : (firstMedia['fileUrl'] as String?),
              thumbnailUrl: (firstMedia['thumbnailUrl'] as String?)?.isNotEmpty == true
                  ? firstMedia['thumbnailUrl'] as String
                  : null,
              downloadUrl: (firstMedia['downloadUrl'] as String?)?.isNotEmpty == true
                  ? firstMedia['downloadUrl'] as String
                  : client.mediaDownloadUrl(row['stored_name']),
              uploadId: _asInt(firstMedia['uploadId'] ?? row['upload_id']),
              mime: (firstMedia['mime'] ?? row['mime'] ?? 'image/jpeg').toString(),
              sizeBytes: _asInt(firstMedia['sizeBytes'] ?? row['size_bytes']),
              imageWidth: _asInt(firstMedia['width'] ?? row['media_width']),
              imageHeight: _asInt(firstMedia['height'] ?? row['media_height']),
              mediaItems: mediaItems,
              fileName: rawFileName.isEmpty ? 'Photo' : rawFileName,
              caption: rawBody,
            );
            break;
          case 'video_note':
            contentType = MessageContentType.video;
            final posterUrl = client.resolvePublicUrl(_firstNonEmpty(<dynamic>[
              row['message_thumbnail_url'],
              row['thumbnail_url'],
            ]));
            final videoNoteDuration = _asDurationSeconds(
              row['upload_media_duration'] ?? row['media_duration'],
            );
            content = VideoContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              downloadUrl: client.mediaDownloadUrl(row['stored_name']),
              thumbnailUrl: posterUrl.isEmpty ? null : posterUrl,
              fileName: rawFileName.isEmpty ? 'video-note.mp4' : rawFileName,
              duration: videoNoteDuration > 0 ? videoNoteDuration : null,
              isVideoNote: true,
              caption: rawBody.trim().isEmpty ? null : rawBody,
              uploadId: _asInt(row['upload_id']),
              mime: (row['mime'] ?? 'video/mp4').toString(),
              sizeBytes: _asInt(row['size_bytes']),
              videoWidth: _asInt(row['media_width']),
              videoHeight: _asInt(row['media_height']),
              storedName: (row['stored_name'] ?? '').toString(),
            );
            break;
          case 'video':
            contentType = MessageContentType.video;
            final videoPoster = client.resolvePublicUrl(_firstNonEmpty(<dynamic>[
              row['message_thumbnail_url'],
              row['thumbnail_url'],
              row['preview_url'],
            ]));
            content = VideoContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              downloadUrl: client.mediaDownloadUrl(row['stored_name']),
              thumbnailUrl: videoPoster.isEmpty ? null : videoPoster,
              fileName: rawFileName.isEmpty ? 'video.mp4' : rawFileName,
              duration: duration > 0 ? duration : null,
              caption: rawBody.trim().isEmpty ? null : rawBody,
              uploadId: _asInt(row['upload_id']),
              mime: (row['mime'] ?? 'video/mp4').toString(),
              sizeBytes: _asInt(row['size_bytes']),
              videoWidth: _asInt(row['media_width']),
              videoHeight: _asInt(row['media_height']),
              storedName: (row['stored_name'] ?? '').toString(),
            );
            break;
          case 'voice':
          case 'music':
          case 'audio':
            contentType = MessageContentType.audio;
            content = AudioContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              downloadUrl: client.mediaDownloadUrl(row['stored_name']),
              fileName: rawFileName.isEmpty
                  ? (kind == 'music' ? 'music.audio' : 'voice.audio')
                  : rawFileName,
              duration: duration > 0 ? duration : null,
              isMusic: kind == 'music',
              title: (row['audio_title'] ?? '').toString().trim().isEmpty
                  ? null
                  : row['audio_title'].toString(),
              artist: (row['audio_artist'] ?? '').toString(),
              album: (row['audio_album'] ?? '').toString(),
              artworkUrl: client.resolvePublicUrl(row['artwork_url']).isEmpty
                  ? null
                  : client.resolvePublicUrl(row['artwork_url']),
              mime: (row['mime'] ?? 'audio/mpeg').toString(),
              sizeBytes: _asInt(row['size_bytes']),
              uploadId: _asInt(row['upload_id']),
              storedName: (row['stored_name'] ?? '').toString(),
            );
            break;
          case 'document':
          case 'file':
            contentType = MessageContentType.file;
            content = DocumentContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              fileName: rawFileName.isEmpty ? 'Document' : rawFileName,
            );
            break;
          case 'gif':
            contentType = MessageContentType.GIF;
            content = GIFContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              fileName: rawFileName.isEmpty ? 'GIF' : rawFileName,
            );
            break;
          case 'sticker':
            contentType = MessageContentType.sticker;
            content = StickerContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              fileName: rawFileName.isEmpty ? rawBody : rawFileName,
            );
            break;
          default:
            contentType = MessageContentType.text;
            content = TextContent(rawBody);
        }

        final forwardedFromId = _asInt(row['forwarded_from_message_id']);
        final isSystem = _asBool(row['is_system']);
        final userStates = <String, MessageState>{};
        final rawUserStates = _asMap(row['user_states']);
        for (final entry in rawUserStates.entries) {
          userStates[entry.key] = MessageState.getType(entry.value.toString());
        }

        messages.add(MessageModel(
          id: messageId.toString(),
          senderId: senderKey,
          messageType: forwardedFromId > 0
              ? MessageType.forward
              : isSystem
                  ? MessageType.announcement
                  : MessageType.normal,
          messageContentType: contentType,
          content: content,
          timestamp: _asDate(row['created_at']) ?? DateTime.now(),
          userStates: userStates,
          parentMessage: _asInt(row['reply_to_id']) > 0
              ? _asInt(row['reply_to_id']).toString()
              : null,
          isForward: forwardedFromId > 0,
          isPinned: _asBool(row['is_pinned']),
          isAnnouncement: isSystem,
          isEdited: row['edited_at'] != null,
          isAppropriate: _asBool(row['is_appropriate'], fallback: true),
          readByCount: _asInt(row['read_by_count']),
          isReadBySomeone: _asBool(row['is_read_by_someone']),
          viewCount: _asInt(row['view_count']),
          reactions: _parseReactions(
            row['reactions'],
            hideAvatars: chatType == ChatType.channel ||
                _asBool(
                  row['reaction_identities_hidden'] ?? row['is_channel_group_mirror'],
                ),
          ),
          reactionIdentitiesHidden: chatType == ChatType.channel ||
              _asBool(
                row['reaction_identities_hidden'] ?? row['is_channel_group_mirror'],
              ),
          reactionSnapshotAvailable: row.containsKey('reactions'),
          editVersion: _asInt(row['edit_version']) > 0
              ? _asInt(row['edit_version'])
              : 1,
        ));
      }

      await _loadRoomListAvatars(<ChatModel>[], senderUsers.values);
      final pagination = _asMap(payload['pagination']);
      final oldestId = _asInt(pagination['oldest_id']);
      var newestId = _asInt(pagination['newest_id']);
      for (final message in messages) {
        final id = int.tryParse(message.id ?? '') ?? 0;
        if (id > newestId) newestId = id;
      }
      final hasMoreNewer = aroundMessageId != null
          ? _asBool(pagination['has_newer'])
          : afterMessageId != null && syncAfterSeconds == null
              ? _asBool(pagination['has_more'])
              : false;
      return (
        appError: null,
        messages: messages,
        users: senderUsers,
        messageUpdates: messageUpdates,
        hasMoreOlder: _asBool(pagination['has_older']),
        oldestMessageId: oldestId > 0 ? oldestId.toString() : null,
        hasMoreNewer: hasMoreNewer,
        newestMessageId: newestId > 0 ? newestId.toString() : null,
      );
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        messageUpdates: <Map<String, dynamic>>[],
        hasMoreOlder: false,
        oldestMessageId: null,
        hasMoreNewer: false,
        newestMessageId: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora text history request failed: ${error.message}');
      return (
        appError: AppError('Failed to fetch ZenoraChat messages.', code: error.response?.statusCode ?? 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        messageUpdates: <Map<String, dynamic>>[],
        hasMoreOlder: false,
        oldestMessageId: null,
        hasMoreNewer: false,
        newestMessageId: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora text history mapping failed: $error');
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to fetch ZenoraChat messages.', code: 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        messageUpdates: <Map<String, dynamic>>[],
        hasMoreOlder: false,
        oldestMessageId: null,
        hasMoreNewer: false,
        newestMessageId: null,
      );
    }
  }


  /// Loads the authoritative pin list and maps each row into Telware's
  /// existing message model so the existing widgets can render it unchanged.
  Future<({
    AppError? appError,
    List<MessageModel> messages,
    List<Map<String, dynamic>> items,
    bool canManagePins,
  })> loadPinnedMessages({required String chatId}) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final client = ZenoraApiClient.instance;
      final payload = await client.fetchPinnedMessages(roomId: roomId);
      final rawItems = payload['pinned_messages'] as List<dynamic>;
      final items = <Map<String, dynamic>>[];
      final messages = <MessageModel>[];
      for (final value in rawItems) {
        final row = _asMap(value);
        final id = _asInt(row['message_id']);
        if (id <= 0) continue;
        items.add(row);
        messages.add(_messageFromPinnedRow(row, client));
      }
      return (
        appError: null,
        messages: messages,
        items: items,
        canManagePins: payload['can_manage_pins'] == true,
      );
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        messages: <MessageModel>[],
        items: <Map<String, dynamic>>[],
        canManagePins: false,
      );
    } on DioException catch (error) {
      return (
        appError: AppError('Failed to fetch pinned messages.', code: error.response?.statusCode ?? 500),
        messages: <MessageModel>[],
        items: <Map<String, dynamic>>[],
        canManagePins: false,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora pinned-message mapping failed: $error');
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to map pinned messages.', code: 500),
        messages: <MessageModel>[],
        items: <Map<String, dynamic>>[],
        canManagePins: false,
      );
    }
  }

  MessageModel _messageFromPinnedRow(
    Map<String, dynamic> row,
    ZenoraApiClient client,
  ) {
    final messageId = _asInt(row['message_id']);
    final senderId = _asInt(row['user_id']).toString();
    final body = (row['body'] ?? '').toString();
    final rawName = (row['original_name'] ?? '').toString();
    final fileUrl = client.resolvePublicUrl(row['file_url']);
    final thumbnailUrl = client.resolvePublicUrl(_firstNonEmpty(<dynamic>[
      row['chat_list_thumbnail_url'],
      row['thumbnail_url'],
      row['message_thumbnail_url'],
    ]));
    final downloadUrl = client.mediaDownloadUrl(row['stored_name']);
    final kind = (row['media_kind'] ?? 'text').toString().toLowerCase();
    final duration = _asDurationSeconds(row['duration']);
    late final MessageContentType contentType;
    late final MessageContent content;

    switch (kind) {
      case 'photo':
      case 'image':
      case 'album':
        contentType = MessageContentType.image;
        content = ImageContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          thumbnailUrl: thumbnailUrl.isEmpty ? null : thumbnailUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: rawName.isEmpty ? 'Photo' : rawName,
          caption: body,
          mime: (row['mime'] ?? 'image/jpeg').toString(),
          sizeBytes: _asInt(row['size_bytes']),
          uploadId: _asInt(row['upload_id']),
        );
        break;
      case 'video':
      case 'video_note':
        contentType = MessageContentType.video;
        content = VideoContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          thumbnailUrl: thumbnailUrl.isEmpty ? null : thumbnailUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: rawName.isEmpty ? 'video.mp4' : rawName,
          duration: duration > 0 ? duration : null,
          isVideoNote: kind == 'video_note',
          caption: body,
          mime: (row['mime'] ?? 'video/mp4').toString(),
          sizeBytes: _asInt(row['size_bytes']),
          uploadId: _asInt(row['upload_id']),
          storedName: (row['stored_name'] ?? '').toString(),
        );
        break;
      case 'voice':
      case 'music':
      case 'audio':
        contentType = MessageContentType.audio;
        final artworkUrl = client.resolvePublicUrl(row['artwork_url']);
        content = AudioContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: rawName.isEmpty ? (kind == 'music' ? 'music.audio' : 'voice.audio') : rawName,
          duration: duration > 0 ? duration : null,
          isMusic: kind == 'music',
          title: (row['audio_title'] ?? '').toString(),
          artist: (row['audio_artist'] ?? '').toString(),
          artworkUrl: artworkUrl.isEmpty ? null : artworkUrl,
          mime: (row['mime'] ?? 'audio/mpeg').toString(),
          sizeBytes: _asInt(row['size_bytes']),
          uploadId: _asInt(row['upload_id']),
          storedName: (row['stored_name'] ?? '').toString(),
        );
        break;
      case 'document':
      case 'file':
        contentType = MessageContentType.file;
        content = DocumentContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: rawName.isEmpty ? 'Document' : rawName,
        );
        break;
      case 'gif':
        contentType = MessageContentType.GIF;
        content = GIFContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: rawName.isEmpty ? 'GIF' : rawName,
        );
        break;
      case 'sticker':
        contentType = MessageContentType.sticker;
        content = StickerContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: rawName.isEmpty ? body : rawName,
        );
        break;
      default:
        contentType = MessageContentType.text;
        content = TextContent(body);
    }

    return MessageModel(
      id: messageId.toString(),
      senderId: senderId,
      messageType: MessageType.normal,
      messageContentType: contentType,
      content: content,
      timestamp: _asDate(row['created_at']) ?? DateTime.now(),
      userStates: <String, MessageState>{},
      parentMessage: _asInt(row['reply_to_id']) > 0
          ? _asInt(row['reply_to_id']).toString()
          : null,
      isPinned: true,
    );
  }

  Future<Map<String, dynamic>> fetchMessagePinContext({
    required String messageId,
  }) async {
    final id = int.tryParse(messageId);
    if (id == null || id <= 0) {
      throw const ZenoraApiException('Invalid message identifier.', 422);
    }
    return ZenoraApiClient.instance.fetchMessagePinContext(messageId: id);
  }

  Future<Map<String, dynamic>> pinMessage({
    required String messageId,
    required String scope,
    bool notifyMembers = true,
  }) async {
    final id = int.tryParse(messageId);
    if (id == null || id <= 0) {
      throw const ZenoraApiException('Message is not synchronized with Zenora yet.', 422);
    }
    final context = await ZenoraApiClient.instance.fetchMessagePinContext(messageId: id);
    if (context['can_pin'] != true ||
        !(context['allowed_scopes'] is List) ||
        !(context['allowed_scopes'] as List).contains(scope)) {
      throw const ZenoraApiException('You do not have permission to pin this message.', 403);
    }
    return ZenoraApiClient.instance.pinMessage(
      messageId: id,
      scope: scope,
      notifyMembers: notifyMembers,
    );
  }

  Future<Map<String, dynamic>> unpinMessage({
    required int pinId,
    required String chatId,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
    }
    return ZenoraApiClient.instance.unpinMessage(pinId: pinId, roomId: roomId);
  }

  Future<Map<String, dynamic>> fetchMessageMutationEvents({
    required String chatId,
    int afterEventId = 0,
    int limit = 50,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
    }
    return ZenoraApiClient.instance.fetchMessageMutationEvents(
      roomId: roomId,
      afterEventId: afterEventId,
      limit: limit,
    );
  }

  Future<({AppError? appError, Map<String, dynamic>? message})> sendTextMessage({
    required String chatId,
    required String text,
    required String clientMessageId,
    String? replyToMessageId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final replyToId = int.tryParse(replyToMessageId ?? '') ?? 0;
      final payload = await ZenoraApiClient.instance.sendTextMessage(
        roomId: roomId,
        text: text,
        clientMessageId: clientMessageId,
        replyToId: replyToId,
      );
      return (appError: null, message: _asMap(payload['message']));
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), message: null);
    } on DioException catch (error) {
      debugPrint('Zenora text send failed: ${error.message}');
      return (appError: AppError('Failed to send ZenoraChat message.', code: error.response?.statusCode ?? 500), message: null);
    } catch (error, stackTrace) {
      debugPrint('Zenora text send failed: $error');
      debugPrint(stackTrace.toString());
      return (appError: AppError('Failed to send ZenoraChat message.', code: 500), message: null);
    }
  }

  Future<({AppError? appError, Map<String, dynamic>? message})>
      editTextMessage({
    required String chatId,
    required String messageId,
    required String text,
    required int expectedEditVersion,
    required String operationId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      final parsedMessageId = int.tryParse(messageId);
      if (roomId == null ||
          roomId <= 0 ||
          parsedMessageId == null ||
          parsedMessageId <= 0) {
        throw const ZenoraApiException(
          'Invalid Zenora message identifier.',
          422,
        );
      }
      final payload = await ZenoraApiClient.instance.editTextMessage(
        roomId: roomId,
        messageId: parsedMessageId,
        text: text,
        expectedEditVersion: expectedEditVersion,
        operationId: operationId,
      );
      return (appError: null, message: _asMap(payload['message']));
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        message: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora text edit failed: ${error.message}');
      return (
        appError: AppError(
          'Failed to edit ZenoraChat message.',
          code: error.response?.statusCode ?? 500,
        ),
        message: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora text edit failed: $error');
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to edit ZenoraChat message.', code: 500),
        message: null,
      );
    }
  }

  Future<({AppError? appError})> markRoomRead({
    required String chatId,
    required int lastReadId,
    int? visibleFromId,
    int? visibleToId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      await ZenoraApiClient.instance.markRoomRead(
        roomId: roomId,
        lastReadId: lastReadId,
        visibleFromId: visibleFromId,
        visibleToId: visibleToId,
      );
      return (appError: null);
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500));
    } on DioException catch (error) {
      return (appError: AppError('Failed to update read status.', code: error.response?.statusCode ?? 500));
    } catch (error) {
      debugPrint('Zenora read status update failed: $error');
      return (appError: AppError('Failed to update read status.', code: 500));
    }
  }

// Fetch user details
  Future<UserModel?> getOtherUser(String sessionId, String userID) async {
    debugPrint('!!! The Other userID: $userID');
    try {
      final response = await _dio.get(
        '/users/$userID',
        options: Options(headers: {'X-Session-Token': sessionId}),
      );

      final data = response.data['data']['user'];

      return UserModel(
        username: data['username'] ?? 'Unknown User',
        screenFirstName: data['screenFirstName'] ?? '',
        screenLastName: data['screenLastName'] ?? '',
        email: data['email'] ?? '',
        photo: data['photo'] ?? '',
        // Default to an empty string or a placeholder URL
        status: data['status'] ?? 'offline',
        bio: data['bio'] ?? '',
        maxFileSize: data['maxFileSize'] ?? 0,
        // Assuming default is 0
        automaticDownloadEnable: data['automaticDownloadEnable'] ?? false,
        lastSeenPrivacy: data['lastSeenPrivacy'] ?? 'everyone',
        readReceiptsEnablePrivacy: data['readReceiptsEnablePrivacy'] ?? true,
        storiesPrivacy: data['storiesPrivacy'] ?? 'everyone',
        picturePrivacy: data['picturePrivacy'] ?? 'everyone',
        invitePermissionsPrivacy:
            data['invitePermissionsPrivacy'] ?? 'everyone',
        phone: data['phone'] ?? 'N/A',
        photoBytes: null,
        // Assuming photoBytes are handled separately
        id: data['id'] ?? 'unknown_id',
      );
    } catch (e) {
      debugPrint('Failed to fetch user details');
      return null;
    }
  }

  Future<({AppError? appError, ChatModel? chat})> getChat(
      String sessionID, String chatID) async {
    try {
      return (appError: null, chat: null);
    } catch (e) {
      debugPrint('!!! Failed to get other user data, ${e.toString()}');
      return (appError: AppError('Chat was not found', code: 404), chat: null);
    }
  }

  Future<({AppError? appError, ChatModel? chat})> createChat(String sessionID,
      String name, String type, List<String> memberIDs) async {
    try {
      final response = await _dio.post(
        '/chats',
        data: {
          'name': name,
          'type': type,
          'members': memberIDs,
        },
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      final chatData = response.data['data'];

      final chatID = chatData['_id'];
      final members = (chatData['members'] as List).cast<String>();

      final chatModel = ChatModel(
        id: chatID,
        title: name,
        userIds: members,
        type: ChatType.getType(type),
        messages: [],
      );

      return (appError: null, chat: chatModel);
    } catch (e) {
      debugPrint('!!! Failed to create chat, ${e.toString()}');
      return (
        appError: AppError('Failed to create chat', code: 500),
        chat: null
      );
    }
  }


  Future<({AppError? appError, Map<String, dynamic>? message})> sendPhotoMessage({
    required String chatId,
    required String filePath,
    required String clientMessageId,
    String? caption,
    String? replyToMessageId,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final payload = await ZenoraApiClient.instance.sendPhotoMessage(
        roomId: roomId,
        filePath: filePath,
        clientMessageId: clientMessageId,
        caption: caption ?? '',
        replyToId: int.tryParse(replyToMessageId ?? '') ?? 0,
        onUploadProgress: onUploadProgress,
      );
      final message = _asMap(payload['message']);
      if (message.isEmpty) {
        throw const ZenoraApiException('ZenoraChat did not return the sent photo.', 502);
      }
      return (appError: null, message: message);
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), message: null);
    } on DioException catch (error) {
      debugPrint('Zenora photo send failed: ${error.message}');
      return (appError: AppError('Failed to send the photo.', code: error.response?.statusCode ?? 500), message: null);
    } catch (error, stackTrace) {
      debugPrint('Zenora photo send failed: $error');
      debugPrint(stackTrace.toString());
      return (appError: AppError('Failed to send the photo.', code: 500), message: null);
    }
  }


  Future<({AppError? appError, Map<String, dynamic>? message})> sendVideoMessage({
    required String chatId,
    required String filePath,
    required String clientMessageId,
    String? caption,
    int durationSeconds = 0,
    String? replyToMessageId,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final payload = await ZenoraApiClient.instance.sendVideoMessage(
        roomId: roomId,
        filePath: filePath,
        clientMessageId: clientMessageId,
        caption: caption ?? '',
        durationSeconds: durationSeconds,
        replyToId: int.tryParse(replyToMessageId ?? '') ?? 0,
        onUploadProgress: onUploadProgress,
      );
      final message = _asMap(payload['message']);
      if (message.isEmpty) {
        throw const ZenoraApiException('ZenoraChat did not return the sent video.', 502);
      }
      return (appError: null, message: message);
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), message: null);
    } on DioException catch (error) {
      debugPrint('Zenora video send failed: ${error.message}');
      return (appError: AppError('Failed to send the video.', code: error.response?.statusCode ?? 500), message: null);
    } catch (error, stackTrace) {
      debugPrint('Zenora video send failed: $error');
      debugPrint(stackTrace.toString());
      return (appError: AppError('Failed to send the video.', code: 500), message: null);
    }
  }

  Future<({AppError? appError, Map<String, dynamic>? message})> sendPhotoAlbum({
    required String chatId,
    required List<String> filePaths,
    String? caption,
    String? replyToMessageId,
    List<int> durationsSeconds = const <int>[],
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final payload = await ZenoraApiClient.instance.sendPhotoAlbum(
        roomId: roomId,
        filePaths: filePaths,
        caption: caption ?? '',
        replyToId: int.tryParse(replyToMessageId ?? '') ?? 0,
        durationsSeconds: durationsSeconds,
        onUploadProgress: onUploadProgress,
      );
      if (payload['ok'] != true || (payload['id'] ?? 0).toString() == '0') {
        throw const ZenoraApiException('ZenoraChat did not finalize the photo album.', 502);
      }
      return (appError: null, message: payload);
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), message: null);
    } on DioException catch (error) {
      debugPrint('Zenora photo album send failed: ${error.message}');
      return (appError: AppError('Failed to send the photo album.', code: error.response?.statusCode ?? 500), message: null);
    } catch (error, stackTrace) {
      debugPrint('Zenora photo album send failed: $error');
      debugPrint(stackTrace.toString());
      return (appError: AppError('Failed to send the photo album.', code: 500), message: null);
    }
  }

  Future<({AppError? appError, Map<String, dynamic>? message})> sendVideoNote({
    required String chatId,
    required String filePath,
    required String clientMessageId,
    String? caption,
    int durationSeconds = 0,
    String? thumbnailPath,
    String? replyToMessageId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final replyToId = int.tryParse(replyToMessageId ?? '') ?? 0;
      final payload = await ZenoraApiClient.instance.sendVideoNote(
        roomId: roomId,
        filePath: filePath,
        clientMessageId: clientMessageId,
        caption: caption ?? '',
        durationSeconds: durationSeconds,
        replyToId: replyToId,
        thumbnailPath: thumbnailPath,
      );
      final message = _asMap(payload['message']);
      if (message.isEmpty) {
        throw const ZenoraApiException('ZenoraChat did not return the sent video note.', 502);
      }
      return (appError: null, message: message);
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        message: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora video note send failed: ' + error.message.toString());
      return (
        appError: AppError(
          'Failed to send the video note.',
          code: error.response?.statusCode ?? 500,
        ),
        message: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora video note send failed: ' + error.toString());
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to send the video note.', code: 500),
        message: null,
      );
    }
  }

  Future<({AppError? appError, Map<String, dynamic>? message})> sendVoiceMessage({
    required String chatId,
    required String filePath,
    required String clientMessageId,
    int durationSeconds = 0,
    String? replyToMessageId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final payload = await ZenoraApiClient.instance.sendVoiceMessage(
        roomId: roomId,
        filePath: filePath,
        clientMessageId: clientMessageId,
        durationSeconds: durationSeconds,
        replyToId: int.tryParse(replyToMessageId ?? '') ?? 0,
      );
      final message = _asMap(payload['message']);
      if (message.isEmpty) {
        throw const ZenoraApiException('ZenoraChat did not return the sent voice message.', 502);
      }
      return (appError: null, message: message);
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        message: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora voice message send failed: ' + error.message.toString());
      return (
        appError: AppError(
          'Failed to send the voice message.',
          code: error.response?.statusCode ?? 500,
        ),
        message: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora voice message send failed: ' + error.toString());
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to send the voice message.', code: 500),
        message: null,
      );
    }
  }

  Future<({AppError? appError, String? url})> uploadMedia(
      String sessionID, String filePath) async {
    try {
      final multipartFile = await MultipartFile.fromFile(filePath);
      final mediaData = FormData.fromMap({
        'file': multipartFile,
      });
      final response = await _dio.post(
        '/chats/media',
        data: mediaData,
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      debugPrint("upload media response: ${response.data}");

      return (
        appError: null,
        url: response.data['data']['mediaFileName'] as String?
      );
    } catch (e) {
      debugPrint('!!! Failed to upload media, ${e.toString()}');
      return (
        appError: AppError('Failed to upload media', code: 500),
        url: null
      );
    }
  }

  Future<({AppError? appError})> muteChat(
      String sessionID, String chatID, int muteUntil) async {
    try {
      final response = await _dio.post(
        '/chats/mute/:$chatID',
        data: {
          'duration': muteUntil,
        },
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      if (response.statusCode == 200) {
        return (appError: null);
      } else {
        return (
          appError: AppError('Failed to mute chat', code: response.statusCode)
        );
      }
    } catch (e) {
      debugPrint('!!! Failed to mute chat, ${e.toString()}');
      return (appError: AppError('Failed to mute chat', code: 500));
    }
  }

  Future<({AppError? appError})> unmuteChat(
      String sessionID, String chatID) async {
    try {
      final response = await _dio.post(
        '/chats/unmute/:$chatID',
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      if (response.statusCode == 200) {
        return (appError: null);
      } else {
        return (
          appError: AppError('Failed to unmute chat', code: response.statusCode)
        );
      }
    } catch (e) {
      debugPrint('!!! Failed to unmute chat, ${e.toString()}');
      return (appError: AppError('Failed to unmute chat', code: 500));
    }
  }

  // updateDraft
  Future<({AppError? appError})> updateDraft(
      String sessionID, String chatID, String draft) async {
    try {
      final response = await _dio.post(
        '/chats/draft/:$chatID',
        data: {
          'draft': draft,
        },
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      if (response.statusCode == 200) {
        return (appError: null);
      } else {
        return (
          appError:
              AppError('Failed to update draft', code: response.statusCode)
        );
      }
    } catch (e) {
      debugPrint('!!! Failed to update draft, ${e.toString()}');
      return (appError: AppError('Failed to update draft', code: 500));
    }
  }

  Future<({AppError? appError, String? draft})> getDraft(
      String sessionID, String userID, String chatID) async {
    try {
      final response = await _dio.get(
        '/chats/get-draft',
        queryParameters: {'userId': userID, 'chatId': chatID},
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      final draft = response.data['drafts'] as String;

      return (appError: null, draft: draft);
    } catch (e) {
      debugPrint('!!! Failed to get draft, ${e.toString()}');
      return (
        appError: AppError('Failed to get draft', code: 500),
        draft: null
      );
    }
  }

  Future<({AppError? appError})> filterGroup(
      String sessionID, String chatID) async {
    try {
      final response = await _dio.patch(
        '/chats/groups/filter/$chatID',
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      debugPrint("message: ${response.data['message']}");

      return (appError: null);
    } catch (e) {
      debugPrint('!!! Failed to filter $chatID, ${e.toString()}');
      return (appError: AppError('Failed to filter', code: 500));
    }
  }

  Future<({AppError? appError})> unFilterGroup(
      String sessionID, String chatID) async {
    try {
      final response = await _dio.patch(
        '/chats/groups/unfilter/$chatID',
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      debugPrint("message: ${response.data['message']}");

      return (appError: null);
    } catch (e) {
      debugPrint('!!! Failed to unFilter $chatID, ${e.toString()}');
      return (appError: AppError('Failed to unFilter', code: 500));
    }
  }

// TODO Implement Fetch Messages
}
), '').trim();
    if (withoutSuffix.isEmpty) return 'is typing...';
    return '${withoutSuffix.replaceAll(' و ', ' and ')} is typing...';
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  static List<dynamic> _asList(dynamic value) =>
      value is List ? value : <dynamic>[];

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  // MySQL DECIMAL media durations are often serialized as strings (e.g. "12.50").
  static int _asDurationSeconds(dynamic value) {
    if (value is num) return value.floor();
    return double.tryParse((value ?? '').toString())?.floor() ?? 0;
  }

  static bool _asBool(dynamic value, {bool fallback = false}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value.toString().toLowerCase();
    if (text == '1' || text == 'true' || text == 'yes') return true;
    if (text == '0' || text == 'false' || text == 'no' || text.isEmpty) return false;
    return fallback;
  }

  static DateTime? _asDate(dynamic value) {
    if (value == null || value.toString().isEmpty) return null;
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt() * 1000);
    }
    return DateTime.tryParse(value.toString());
  }

  static String _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Future<
      ({
        AppError? appError,
        List<ChatModel> chats,
        Map<String, UserModel> users,
        List<Map<String, dynamic>> unreadMsgsQuery,
      })> _getAllGroups(String sessionId, String userID) async {
    List<ChatModel> chats = [];

    try {
      final response = await _dio.get(
        '/users/all-groups',
        options: Options(headers: {'X-Session-Token': sessionId}),
      );

      final groupsData =
          response.data['data']['groupsAndChannels'] as List? ?? [];

      // Iterate through chats and map users
      for (var group in groupsData) {
        // todo(ahmed) make this list only for the normal members
        final members = (group['members'] as List)
            .map((member) => member['user'] as String)
            .toList();

        final admins = (group['members'] as List)
            .where((member) => member['Role'] == 'admin')
            .map((member) => member['user'] as String)
            .toList();

        final creators = (group['members'] as List)
            .where((member) => member['Role'] == 'creator')
            .map((member) => member['user'] as String)
            .toList();

        String chatTitle = 'Invalid Chat';

        bool messagingPermission = true;
        if (group['type'] == 'group') {
          chatTitle = group['name'] ?? 'Group Chat';
          messagingPermission = group['messagingPermission'];
        } else if (group['type'] == 'channel') {
          chatTitle = group['name'] ?? 'Channel';
          messagingPermission = group['messagingPermission'];
        } else {
          chatTitle = 'Error in chat';
        }

        // todo(ahmed): store the creators list as well as the isSeen, isDeleted attributes
        // should it be sent in the first place if it is deleted?
        final chatModel = ChatModel(
          id: group['id'],
          title: chatTitle,
          userIds: members,
          admins: admins,
          type: ChatType.getType(group['type']),
          messages: [],
          creators: creators,
          downloadingPermission: group['downloadingPermission'],
          isFiltered: group['isFilterd'],
          messagingPermission: messagingPermission,
          photo: group['picture'],
          createdAt: group['createdAt'] != null
              ? DateTime.parse(group['createdAt'])
              : DateTime.now(),
        );

        chats.add(chatModel);
      }

      return (
        chats: chats,
        users: <String, UserModel>{},
        appError: null,
        unreadMsgsQuery: <Map<String, dynamic>>[]
      );
    } catch (e, stackTrace) {
      debugPrint('!!! error in receiving the groups for admin');
      debugPrint(e.toString());
      debugPrint(stackTrace.toString());
      return (
        chats: <ChatModel>[],
        users: <String, UserModel>{},
        appError: AppError('Failed to fetch groups for admin', code: 500),
        unreadMsgsQuery: <Map<String, dynamic>>[],
      );
    }
  }

  MessageModel _createMsg({
    required Map<dynamic, dynamic> message,
    required String? encryptionKey,
    required String? initializationVector,
    required ChatType chatType,
    required bool isFiltered,
  }) {
    Map<String, MessageState> userStates = {};
    MessageContentType contentType =
        MessageContentType.getType(message['contentType'] ?? 'text');
    MessageContent? content;

    final Map<String, String> userStatesMap = message['userStates'] ?? {};

    for (var entry in userStatesMap.entries) {
      userStates[entry.key] = MessageState.getType(entry.value);
    }

    final encryptionService = EncryptionService.instance;

    String text = encryptionService.decrypt(
      chatType: chatType,
      msg: message['content'],
      encryptionKey: encryptionKey,
      initializationVector: initializationVector,
    );

    if (isFiltered && message['isAppropriate'] == false) {
      text = 'This message has inappropriate content.';
    }

    // TODO: needs to be modified to match the response fields
    content = createMessageContent(
      contentType: contentType,
      text: text,
      fileName: message['fileName'],
      mediaUrl: message['media'],
    );

    final threadMessages =
        (message['threadMessages'] as List).map((e) => e as String).toList();

    // the connumicationType attribute is extra
    return MessageModel(
      id: message['id'],
      senderId: message['senderId'],
      messageContentType: contentType,
      messageType: MessageType.getType(message['type'] ?? 'unknown'),
      content: content,
      timestamp: message['timestamp'] != null
          ? DateTime.parse(message['timestamp'])
          : DateTime.now(),
      userStates: userStates,
      isForward: message['isForward'] ?? false,
      isPinned: message['isPinned'] ?? false,
      isAnnouncement: message['isAnnouncement'],
      threadMessages: threadMessages,
      parentMessage: message['parentMessageId'],
      isAppropriate: message['isAppropriate'],
      isEdited: message['isEdited'],
    );
  }

  Future<
      ({
        AppError? appError,
        List<MessageModel> messages,
        Map<String, UserModel> users,
        List<Map<String, dynamic>> messageUpdates,
        bool hasMoreOlder,
        String? oldestMessageId,
        bool hasMoreNewer,
        String? newestMessageId,
      })> loadOldMsgs({
    required String sessionId,
    required String chatId,
    int count = 20,
    String pageMsgId = '',
    int? afterMessageId,
    int? aroundMessageId,
    bool includeEdits = false,
    bool includeDeleted = false,
    int? syncAfterSeconds,
    int? fromMessageId,
    int? toMessageId,
    required String encryptionKey,
    required String initializationVector,
    required ChatType chatType,
    required bool isFiltered,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final beforeMessageId = pageMsgId.trim().isEmpty ? null : int.tryParse(pageMsgId);
      if (pageMsgId.trim().isNotEmpty && (beforeMessageId == null || beforeMessageId <= 0)) {
        throw const ZenoraApiException('Invalid older-history cursor.', 422);
      }
      if (afterMessageId != null && afterMessageId < 0) {
        throw const ZenoraApiException('Invalid newer-history cursor.', 422);
      }
      final cursorCount = <int?>[
        beforeMessageId,
        afterMessageId,
        aroundMessageId,
      ].where((value) => value != null).length;
      if (cursorCount > 1 || (aroundMessageId != null && aroundMessageId <= 0)) {
        throw const ZenoraApiException('History cursors cannot be combined.', 422);
      }

      final client = ZenoraApiClient.instance;
      final payload = await client.fetchMessages(
        roomId: roomId,
        limit: count,
        beforeMessageId: beforeMessageId,
        afterMessageId: afterMessageId,
        aroundMessageId: aroundMessageId,
        includeEdits: includeEdits,
        includeDeleted: includeDeleted,
        syncAfterSeconds: syncAfterSeconds,
        fromMessageId: fromMessageId,
        toMessageId: toMessageId,
      );
      final rows = payload['messages'] as List<dynamic>;
      final senderUsers = <String, UserModel>{};
      final messages = <MessageModel>[];
      final messageUpdates = <Map<String, dynamic>>[];

      for (final value in rows) {
        final row = _asMap(value);
        final messageId = _asInt(row['id']);
        if (messageId <= 0) continue;
        if (_asBool(row['is_update_only'])) {
          final identitiesHidden = chatType == ChatType.channel ||
              _asBool(
                row['reaction_identities_hidden'] ?? row['is_channel_group_mirror'],
              );
          final update = <String, dynamic>{
            ...row,
            'reaction_identities_hidden': identitiesHidden,
          };

          // Update-only rows also carry edit/delete/read metadata. Only add
          // reaction_models when the server actually sent the reactions key;
          // an omitted key is not an authoritative empty reaction snapshot.
          if (row.containsKey('reactions')) {
            update['reaction_snapshot_available'] = true;
            update['reaction_models'] = _parseReactions(
              row['reactions'],
              hideAvatars: identitiesHidden,
            );
          }
          messageUpdates.add(update);
          continue;
        }
        final senderId = _asInt(row['user_id']);
        final senderKey = senderId.toString();
        if (senderId > 0 && senderKey != _asInt(payload['me_id']).toString()) {
          senderUsers[senderKey] = _zenoraUser(
            id: senderKey,
            username: (row['username'] ?? '').toString(),
            displayName: (row['display_name'] ?? '').toString(),
            avatar: (row['avatar_path'] ?? '').toString(),
            isOnline: false,
            client: client,
          );
        }

        final kind = normalizeZenoraMediaKind(row);
        final rawBody = (row['body'] ?? '').toString();
        final rawFileName = (row['original_name'] ?? '').toString();
        final mediaUrl = client.resolvePublicUrl(row['file_url']);
        final duration = _asDurationSeconds(row['media_duration'] ?? row['upload_media_duration']);
        late MessageContentType contentType;
        late MessageContent content;

        switch (kind) {
          case 'photo':
          case 'image':
          case 'album':
            contentType = MessageContentType.image;
            final rawMediaItems = row['media_items'] is List
                ? (row['media_items'] as List)
                : <dynamic>[row];
            final mediaItems = rawMediaItems.map((value) {
              final item = _asMap(value);
              final thumbnail = _firstNonEmpty(<dynamic>[
                item['thumbnail_url'],
                item['message_thumbnail_url'],
                item['chat_thumbnail_url'],
                item['preview_url'],
              ]);
              final itemMime = (item['mime'] ?? 'application/octet-stream').toString();
              return <String, dynamic>{
                'uploadId': _asInt(item['upload_id']),
                'fileName': (item['original_name'] ?? 'Media').toString(),
                'mime': itemMime,
                'mediaKind': normalizeZenoraMediaItemKind(item),
                'duration': _asDurationSeconds(item['media_duration']),
                'sizeBytes': _asInt(item['size_bytes']),
                'width': _asInt(item['image_width'] ?? item['media_width']),
                'height': _asInt(item['image_height'] ?? item['media_height']),
                'storedName': (item['stored_name'] ?? '').toString(),
                'fileUrl': client.resolvePublicUrl(item['file_url']),
                'thumbnailUrl': client.resolvePublicUrl(thumbnail),
                'downloadUrl': client.mediaDownloadUrl(item['stored_name']),
                'filePath': '',
              };
            }).toList();
            final firstMedia = mediaItems.isNotEmpty ? mediaItems.first : <String, dynamic>{};
            content = ImageContent(
              mediaUrl: mediaUrl.isNotEmpty ? mediaUrl : (firstMedia['fileUrl'] as String?),
              thumbnailUrl: (firstMedia['thumbnailUrl'] as String?)?.isNotEmpty == true
                  ? firstMedia['thumbnailUrl'] as String
                  : null,
              downloadUrl: (firstMedia['downloadUrl'] as String?)?.isNotEmpty == true
                  ? firstMedia['downloadUrl'] as String
                  : client.mediaDownloadUrl(row['stored_name']),
              uploadId: _asInt(firstMedia['uploadId'] ?? row['upload_id']),
              mime: (firstMedia['mime'] ?? row['mime'] ?? 'image/jpeg').toString(),
              sizeBytes: _asInt(firstMedia['sizeBytes'] ?? row['size_bytes']),
              imageWidth: _asInt(firstMedia['width'] ?? row['media_width']),
              imageHeight: _asInt(firstMedia['height'] ?? row['media_height']),
              mediaItems: mediaItems,
              fileName: rawFileName.isEmpty ? 'Photo' : rawFileName,
              caption: rawBody,
            );
            break;
          case 'video_note':
            contentType = MessageContentType.video;
            final posterUrl = client.resolvePublicUrl(_firstNonEmpty(<dynamic>[
              row['message_thumbnail_url'],
              row['thumbnail_url'],
            ]));
            final videoNoteDuration = _asDurationSeconds(
              row['upload_media_duration'] ?? row['media_duration'],
            );
            content = VideoContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              downloadUrl: client.mediaDownloadUrl(row['stored_name']),
              thumbnailUrl: posterUrl.isEmpty ? null : posterUrl,
              fileName: rawFileName.isEmpty ? 'video-note.mp4' : rawFileName,
              duration: videoNoteDuration > 0 ? videoNoteDuration : null,
              isVideoNote: true,
              caption: rawBody.trim().isEmpty ? null : rawBody,
              uploadId: _asInt(row['upload_id']),
              mime: (row['mime'] ?? 'video/mp4').toString(),
              sizeBytes: _asInt(row['size_bytes']),
              videoWidth: _asInt(row['media_width']),
              videoHeight: _asInt(row['media_height']),
              storedName: (row['stored_name'] ?? '').toString(),
            );
            break;
          case 'video':
            contentType = MessageContentType.video;
            final videoPoster = client.resolvePublicUrl(_firstNonEmpty(<dynamic>[
              row['message_thumbnail_url'],
              row['thumbnail_url'],
              row['preview_url'],
            ]));
            content = VideoContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              downloadUrl: client.mediaDownloadUrl(row['stored_name']),
              thumbnailUrl: videoPoster.isEmpty ? null : videoPoster,
              fileName: rawFileName.isEmpty ? 'video.mp4' : rawFileName,
              duration: duration > 0 ? duration : null,
              caption: rawBody.trim().isEmpty ? null : rawBody,
              uploadId: _asInt(row['upload_id']),
              mime: (row['mime'] ?? 'video/mp4').toString(),
              sizeBytes: _asInt(row['size_bytes']),
              videoWidth: _asInt(row['media_width']),
              videoHeight: _asInt(row['media_height']),
              storedName: (row['stored_name'] ?? '').toString(),
            );
            break;
          case 'voice':
          case 'music':
          case 'audio':
            contentType = MessageContentType.audio;
            content = AudioContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              downloadUrl: client.mediaDownloadUrl(row['stored_name']),
              fileName: rawFileName.isEmpty
                  ? (kind == 'music' ? 'music.audio' : 'voice.audio')
                  : rawFileName,
              duration: duration > 0 ? duration : null,
              isMusic: kind == 'music',
              title: (row['audio_title'] ?? '').toString().trim().isEmpty
                  ? null
                  : row['audio_title'].toString(),
              artist: (row['audio_artist'] ?? '').toString(),
              album: (row['audio_album'] ?? '').toString(),
              artworkUrl: client.resolvePublicUrl(row['artwork_url']).isEmpty
                  ? null
                  : client.resolvePublicUrl(row['artwork_url']),
              mime: (row['mime'] ?? 'audio/mpeg').toString(),
              sizeBytes: _asInt(row['size_bytes']),
              uploadId: _asInt(row['upload_id']),
              storedName: (row['stored_name'] ?? '').toString(),
            );
            break;
          case 'document':
          case 'file':
            contentType = MessageContentType.file;
            content = DocumentContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              fileName: rawFileName.isEmpty ? 'Document' : rawFileName,
            );
            break;
          case 'gif':
            contentType = MessageContentType.GIF;
            content = GIFContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              fileName: rawFileName.isEmpty ? 'GIF' : rawFileName,
            );
            break;
          case 'sticker':
            contentType = MessageContentType.sticker;
            content = StickerContent(
              mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
              fileName: rawFileName.isEmpty ? rawBody : rawFileName,
            );
            break;
          default:
            contentType = MessageContentType.text;
            content = TextContent(rawBody);
        }

        final forwardedFromId = _asInt(row['forwarded_from_message_id']);
        final isSystem = _asBool(row['is_system']);
        final userStates = <String, MessageState>{};
        final rawUserStates = _asMap(row['user_states']);
        for (final entry in rawUserStates.entries) {
          userStates[entry.key] = MessageState.getType(entry.value.toString());
        }

        messages.add(MessageModel(
          id: messageId.toString(),
          senderId: senderKey,
          messageType: forwardedFromId > 0
              ? MessageType.forward
              : isSystem
                  ? MessageType.announcement
                  : MessageType.normal,
          messageContentType: contentType,
          content: content,
          timestamp: _asDate(row['created_at']) ?? DateTime.now(),
          userStates: userStates,
          parentMessage: _asInt(row['reply_to_id']) > 0
              ? _asInt(row['reply_to_id']).toString()
              : null,
          isForward: forwardedFromId > 0,
          isPinned: _asBool(row['is_pinned']),
          isAnnouncement: isSystem,
          isEdited: row['edited_at'] != null,
          isAppropriate: _asBool(row['is_appropriate'], fallback: true),
          readByCount: _asInt(row['read_by_count']),
          isReadBySomeone: _asBool(row['is_read_by_someone']),
          viewCount: _asInt(row['view_count']),
          reactions: _parseReactions(
            row['reactions'],
            hideAvatars: chatType == ChatType.channel ||
                _asBool(
                  row['reaction_identities_hidden'] ?? row['is_channel_group_mirror'],
                ),
          ),
          reactionIdentitiesHidden: chatType == ChatType.channel ||
              _asBool(
                row['reaction_identities_hidden'] ?? row['is_channel_group_mirror'],
              ),
          reactionSnapshotAvailable: row.containsKey('reactions'),
          editVersion: _asInt(row['edit_version']) > 0
              ? _asInt(row['edit_version'])
              : 1,
        ));
      }

      await _loadRoomListAvatars(<ChatModel>[], senderUsers.values);
      final pagination = _asMap(payload['pagination']);
      final oldestId = _asInt(pagination['oldest_id']);
      var newestId = _asInt(pagination['newest_id']);
      for (final message in messages) {
        final id = int.tryParse(message.id ?? '') ?? 0;
        if (id > newestId) newestId = id;
      }
      final hasMoreNewer = aroundMessageId != null
          ? _asBool(pagination['has_newer'])
          : afterMessageId != null && syncAfterSeconds == null
              ? _asBool(pagination['has_more'])
              : false;
      return (
        appError: null,
        messages: messages,
        users: senderUsers,
        messageUpdates: messageUpdates,
        hasMoreOlder: _asBool(pagination['has_older']),
        oldestMessageId: oldestId > 0 ? oldestId.toString() : null,
        hasMoreNewer: hasMoreNewer,
        newestMessageId: newestId > 0 ? newestId.toString() : null,
      );
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        messageUpdates: <Map<String, dynamic>>[],
        hasMoreOlder: false,
        oldestMessageId: null,
        hasMoreNewer: false,
        newestMessageId: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora text history request failed: ${error.message}');
      return (
        appError: AppError('Failed to fetch ZenoraChat messages.', code: error.response?.statusCode ?? 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        messageUpdates: <Map<String, dynamic>>[],
        hasMoreOlder: false,
        oldestMessageId: null,
        hasMoreNewer: false,
        newestMessageId: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora text history mapping failed: $error');
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to fetch ZenoraChat messages.', code: 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        messageUpdates: <Map<String, dynamic>>[],
        hasMoreOlder: false,
        oldestMessageId: null,
        hasMoreNewer: false,
        newestMessageId: null,
      );
    }
  }


  /// Loads the authoritative pin list and maps each row into Telware's
  /// existing message model so the existing widgets can render it unchanged.
  Future<({
    AppError? appError,
    List<MessageModel> messages,
    List<Map<String, dynamic>> items,
    bool canManagePins,
  })> loadPinnedMessages({required String chatId}) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final client = ZenoraApiClient.instance;
      final payload = await client.fetchPinnedMessages(roomId: roomId);
      final rawItems = payload['pinned_messages'] as List<dynamic>;
      final items = <Map<String, dynamic>>[];
      final messages = <MessageModel>[];
      for (final value in rawItems) {
        final row = _asMap(value);
        final id = _asInt(row['message_id']);
        if (id <= 0) continue;
        items.add(row);
        messages.add(_messageFromPinnedRow(row, client));
      }
      return (
        appError: null,
        messages: messages,
        items: items,
        canManagePins: payload['can_manage_pins'] == true,
      );
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        messages: <MessageModel>[],
        items: <Map<String, dynamic>>[],
        canManagePins: false,
      );
    } on DioException catch (error) {
      return (
        appError: AppError('Failed to fetch pinned messages.', code: error.response?.statusCode ?? 500),
        messages: <MessageModel>[],
        items: <Map<String, dynamic>>[],
        canManagePins: false,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora pinned-message mapping failed: $error');
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to map pinned messages.', code: 500),
        messages: <MessageModel>[],
        items: <Map<String, dynamic>>[],
        canManagePins: false,
      );
    }
  }

  MessageModel _messageFromPinnedRow(
    Map<String, dynamic> row,
    ZenoraApiClient client,
  ) {
    final messageId = _asInt(row['message_id']);
    final senderId = _asInt(row['user_id']).toString();
    final body = (row['body'] ?? '').toString();
    final rawName = (row['original_name'] ?? '').toString();
    final fileUrl = client.resolvePublicUrl(row['file_url']);
    final thumbnailUrl = client.resolvePublicUrl(_firstNonEmpty(<dynamic>[
      row['chat_list_thumbnail_url'],
      row['thumbnail_url'],
      row['message_thumbnail_url'],
    ]));
    final downloadUrl = client.mediaDownloadUrl(row['stored_name']);
    final kind = (row['media_kind'] ?? 'text').toString().toLowerCase();
    final duration = _asDurationSeconds(row['duration']);
    late final MessageContentType contentType;
    late final MessageContent content;

    switch (kind) {
      case 'photo':
      case 'image':
      case 'album':
        contentType = MessageContentType.image;
        content = ImageContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          thumbnailUrl: thumbnailUrl.isEmpty ? null : thumbnailUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: rawName.isEmpty ? 'Photo' : rawName,
          caption: body,
          mime: (row['mime'] ?? 'image/jpeg').toString(),
          sizeBytes: _asInt(row['size_bytes']),
          uploadId: _asInt(row['upload_id']),
        );
        break;
      case 'video':
      case 'video_note':
        contentType = MessageContentType.video;
        content = VideoContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          thumbnailUrl: thumbnailUrl.isEmpty ? null : thumbnailUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: rawName.isEmpty ? 'video.mp4' : rawName,
          duration: duration > 0 ? duration : null,
          isVideoNote: kind == 'video_note',
          caption: body,
          mime: (row['mime'] ?? 'video/mp4').toString(),
          sizeBytes: _asInt(row['size_bytes']),
          uploadId: _asInt(row['upload_id']),
          storedName: (row['stored_name'] ?? '').toString(),
        );
        break;
      case 'voice':
      case 'music':
      case 'audio':
        contentType = MessageContentType.audio;
        final artworkUrl = client.resolvePublicUrl(row['artwork_url']);
        content = AudioContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: rawName.isEmpty ? (kind == 'music' ? 'music.audio' : 'voice.audio') : rawName,
          duration: duration > 0 ? duration : null,
          isMusic: kind == 'music',
          title: (row['audio_title'] ?? '').toString(),
          artist: (row['audio_artist'] ?? '').toString(),
          artworkUrl: artworkUrl.isEmpty ? null : artworkUrl,
          mime: (row['mime'] ?? 'audio/mpeg').toString(),
          sizeBytes: _asInt(row['size_bytes']),
          uploadId: _asInt(row['upload_id']),
          storedName: (row['stored_name'] ?? '').toString(),
        );
        break;
      case 'document':
      case 'file':
        contentType = MessageContentType.file;
        content = DocumentContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: rawName.isEmpty ? 'Document' : rawName,
        );
        break;
      case 'gif':
        contentType = MessageContentType.GIF;
        content = GIFContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: rawName.isEmpty ? 'GIF' : rawName,
        );
        break;
      case 'sticker':
        contentType = MessageContentType.sticker;
        content = StickerContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: rawName.isEmpty ? body : rawName,
        );
        break;
      default:
        contentType = MessageContentType.text;
        content = TextContent(body);
    }

    return MessageModel(
      id: messageId.toString(),
      senderId: senderId,
      messageType: MessageType.normal,
      messageContentType: contentType,
      content: content,
      timestamp: _asDate(row['created_at']) ?? DateTime.now(),
      userStates: <String, MessageState>{},
      parentMessage: _asInt(row['reply_to_id']) > 0
          ? _asInt(row['reply_to_id']).toString()
          : null,
      isPinned: true,
    );
  }

  Future<Map<String, dynamic>> fetchMessagePinContext({
    required String messageId,
  }) async {
    final id = int.tryParse(messageId);
    if (id == null || id <= 0) {
      throw const ZenoraApiException('Invalid message identifier.', 422);
    }
    return ZenoraApiClient.instance.fetchMessagePinContext(messageId: id);
  }

  Future<Map<String, dynamic>> pinMessage({
    required String messageId,
    required String scope,
    bool notifyMembers = true,
  }) async {
    final id = int.tryParse(messageId);
    if (id == null || id <= 0) {
      throw const ZenoraApiException('Message is not synchronized with Zenora yet.', 422);
    }
    final context = await ZenoraApiClient.instance.fetchMessagePinContext(messageId: id);
    if (context['can_pin'] != true ||
        !(context['allowed_scopes'] is List) ||
        !(context['allowed_scopes'] as List).contains(scope)) {
      throw const ZenoraApiException('You do not have permission to pin this message.', 403);
    }
    return ZenoraApiClient.instance.pinMessage(
      messageId: id,
      scope: scope,
      notifyMembers: notifyMembers,
    );
  }

  Future<Map<String, dynamic>> unpinMessage({
    required int pinId,
    required String chatId,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
    }
    return ZenoraApiClient.instance.unpinMessage(pinId: pinId, roomId: roomId);
  }

  Future<Map<String, dynamic>> fetchMessageMutationEvents({
    required String chatId,
    int afterEventId = 0,
    int limit = 50,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
    }
    return ZenoraApiClient.instance.fetchMessageMutationEvents(
      roomId: roomId,
      afterEventId: afterEventId,
      limit: limit,
    );
  }

  Future<({AppError? appError, Map<String, dynamic>? message})> sendTextMessage({
    required String chatId,
    required String text,
    required String clientMessageId,
    String? replyToMessageId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final replyToId = int.tryParse(replyToMessageId ?? '') ?? 0;
      final payload = await ZenoraApiClient.instance.sendTextMessage(
        roomId: roomId,
        text: text,
        clientMessageId: clientMessageId,
        replyToId: replyToId,
      );
      return (appError: null, message: _asMap(payload['message']));
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), message: null);
    } on DioException catch (error) {
      debugPrint('Zenora text send failed: ${error.message}');
      return (appError: AppError('Failed to send ZenoraChat message.', code: error.response?.statusCode ?? 500), message: null);
    } catch (error, stackTrace) {
      debugPrint('Zenora text send failed: $error');
      debugPrint(stackTrace.toString());
      return (appError: AppError('Failed to send ZenoraChat message.', code: 500), message: null);
    }
  }

  Future<({AppError? appError, Map<String, dynamic>? message})>
      editTextMessage({
    required String chatId,
    required String messageId,
    required String text,
    required int expectedEditVersion,
    required String operationId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      final parsedMessageId = int.tryParse(messageId);
      if (roomId == null ||
          roomId <= 0 ||
          parsedMessageId == null ||
          parsedMessageId <= 0) {
        throw const ZenoraApiException(
          'Invalid Zenora message identifier.',
          422,
        );
      }
      final payload = await ZenoraApiClient.instance.editTextMessage(
        roomId: roomId,
        messageId: parsedMessageId,
        text: text,
        expectedEditVersion: expectedEditVersion,
        operationId: operationId,
      );
      return (appError: null, message: _asMap(payload['message']));
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        message: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora text edit failed: ${error.message}');
      return (
        appError: AppError(
          'Failed to edit ZenoraChat message.',
          code: error.response?.statusCode ?? 500,
        ),
        message: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora text edit failed: $error');
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to edit ZenoraChat message.', code: 500),
        message: null,
      );
    }
  }

  Future<({AppError? appError})> markRoomRead({
    required String chatId,
    required int lastReadId,
    int? visibleFromId,
    int? visibleToId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      await ZenoraApiClient.instance.markRoomRead(
        roomId: roomId,
        lastReadId: lastReadId,
        visibleFromId: visibleFromId,
        visibleToId: visibleToId,
      );
      return (appError: null);
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500));
    } on DioException catch (error) {
      return (appError: AppError('Failed to update read status.', code: error.response?.statusCode ?? 500));
    } catch (error) {
      debugPrint('Zenora read status update failed: $error');
      return (appError: AppError('Failed to update read status.', code: 500));
    }
  }

// Fetch user details
  Future<UserModel?> getOtherUser(String sessionId, String userID) async {
    debugPrint('!!! The Other userID: $userID');
    try {
      final response = await _dio.get(
        '/users/$userID',
        options: Options(headers: {'X-Session-Token': sessionId}),
      );

      final data = response.data['data']['user'];

      return UserModel(
        username: data['username'] ?? 'Unknown User',
        screenFirstName: data['screenFirstName'] ?? '',
        screenLastName: data['screenLastName'] ?? '',
        email: data['email'] ?? '',
        photo: data['photo'] ?? '',
        // Default to an empty string or a placeholder URL
        status: data['status'] ?? 'offline',
        bio: data['bio'] ?? '',
        maxFileSize: data['maxFileSize'] ?? 0,
        // Assuming default is 0
        automaticDownloadEnable: data['automaticDownloadEnable'] ?? false,
        lastSeenPrivacy: data['lastSeenPrivacy'] ?? 'everyone',
        readReceiptsEnablePrivacy: data['readReceiptsEnablePrivacy'] ?? true,
        storiesPrivacy: data['storiesPrivacy'] ?? 'everyone',
        picturePrivacy: data['picturePrivacy'] ?? 'everyone',
        invitePermissionsPrivacy:
            data['invitePermissionsPrivacy'] ?? 'everyone',
        phone: data['phone'] ?? 'N/A',
        photoBytes: null,
        // Assuming photoBytes are handled separately
        id: data['id'] ?? 'unknown_id',
      );
    } catch (e) {
      debugPrint('Failed to fetch user details');
      return null;
    }
  }

  Future<({AppError? appError, ChatModel? chat})> getChat(
      String sessionID, String chatID) async {
    try {
      return (appError: null, chat: null);
    } catch (e) {
      debugPrint('!!! Failed to get other user data, ${e.toString()}');
      return (appError: AppError('Chat was not found', code: 404), chat: null);
    }
  }

  Future<({AppError? appError, ChatModel? chat})> createChat(String sessionID,
      String name, String type, List<String> memberIDs) async {
    try {
      final response = await _dio.post(
        '/chats',
        data: {
          'name': name,
          'type': type,
          'members': memberIDs,
        },
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      final chatData = response.data['data'];

      final chatID = chatData['_id'];
      final members = (chatData['members'] as List).cast<String>();

      final chatModel = ChatModel(
        id: chatID,
        title: name,
        userIds: members,
        type: ChatType.getType(type),
        messages: [],
      );

      return (appError: null, chat: chatModel);
    } catch (e) {
      debugPrint('!!! Failed to create chat, ${e.toString()}');
      return (
        appError: AppError('Failed to create chat', code: 500),
        chat: null
      );
    }
  }


  Future<({AppError? appError, Map<String, dynamic>? message})> sendPhotoMessage({
    required String chatId,
    required String filePath,
    required String clientMessageId,
    String? caption,
    String? replyToMessageId,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final payload = await ZenoraApiClient.instance.sendPhotoMessage(
        roomId: roomId,
        filePath: filePath,
        clientMessageId: clientMessageId,
        caption: caption ?? '',
        replyToId: int.tryParse(replyToMessageId ?? '') ?? 0,
        onUploadProgress: onUploadProgress,
      );
      final message = _asMap(payload['message']);
      if (message.isEmpty) {
        throw const ZenoraApiException('ZenoraChat did not return the sent photo.', 502);
      }
      return (appError: null, message: message);
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), message: null);
    } on DioException catch (error) {
      debugPrint('Zenora photo send failed: ${error.message}');
      return (appError: AppError('Failed to send the photo.', code: error.response?.statusCode ?? 500), message: null);
    } catch (error, stackTrace) {
      debugPrint('Zenora photo send failed: $error');
      debugPrint(stackTrace.toString());
      return (appError: AppError('Failed to send the photo.', code: 500), message: null);
    }
  }


  Future<({AppError? appError, Map<String, dynamic>? message})> sendVideoMessage({
    required String chatId,
    required String filePath,
    required String clientMessageId,
    String? caption,
    int durationSeconds = 0,
    String? replyToMessageId,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final payload = await ZenoraApiClient.instance.sendVideoMessage(
        roomId: roomId,
        filePath: filePath,
        clientMessageId: clientMessageId,
        caption: caption ?? '',
        durationSeconds: durationSeconds,
        replyToId: int.tryParse(replyToMessageId ?? '') ?? 0,
        onUploadProgress: onUploadProgress,
      );
      final message = _asMap(payload['message']);
      if (message.isEmpty) {
        throw const ZenoraApiException('ZenoraChat did not return the sent video.', 502);
      }
      return (appError: null, message: message);
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), message: null);
    } on DioException catch (error) {
      debugPrint('Zenora video send failed: ${error.message}');
      return (appError: AppError('Failed to send the video.', code: error.response?.statusCode ?? 500), message: null);
    } catch (error, stackTrace) {
      debugPrint('Zenora video send failed: $error');
      debugPrint(stackTrace.toString());
      return (appError: AppError('Failed to send the video.', code: 500), message: null);
    }
  }

  Future<({AppError? appError, Map<String, dynamic>? message})> sendPhotoAlbum({
    required String chatId,
    required List<String> filePaths,
    String? caption,
    String? replyToMessageId,
    List<int> durationsSeconds = const <int>[],
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final payload = await ZenoraApiClient.instance.sendPhotoAlbum(
        roomId: roomId,
        filePaths: filePaths,
        caption: caption ?? '',
        replyToId: int.tryParse(replyToMessageId ?? '') ?? 0,
        durationsSeconds: durationsSeconds,
        onUploadProgress: onUploadProgress,
      );
      if (payload['ok'] != true || (payload['id'] ?? 0).toString() == '0') {
        throw const ZenoraApiException('ZenoraChat did not finalize the photo album.', 502);
      }
      return (appError: null, message: payload);
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), message: null);
    } on DioException catch (error) {
      debugPrint('Zenora photo album send failed: ${error.message}');
      return (appError: AppError('Failed to send the photo album.', code: error.response?.statusCode ?? 500), message: null);
    } catch (error, stackTrace) {
      debugPrint('Zenora photo album send failed: $error');
      debugPrint(stackTrace.toString());
      return (appError: AppError('Failed to send the photo album.', code: 500), message: null);
    }
  }

  Future<({AppError? appError, Map<String, dynamic>? message})> sendVideoNote({
    required String chatId,
    required String filePath,
    required String clientMessageId,
    String? caption,
    int durationSeconds = 0,
    String? thumbnailPath,
    String? replyToMessageId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final replyToId = int.tryParse(replyToMessageId ?? '') ?? 0;
      final payload = await ZenoraApiClient.instance.sendVideoNote(
        roomId: roomId,
        filePath: filePath,
        clientMessageId: clientMessageId,
        caption: caption ?? '',
        durationSeconds: durationSeconds,
        replyToId: replyToId,
        thumbnailPath: thumbnailPath,
      );
      final message = _asMap(payload['message']);
      if (message.isEmpty) {
        throw const ZenoraApiException('ZenoraChat did not return the sent video note.', 502);
      }
      return (appError: null, message: message);
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        message: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora video note send failed: ' + error.message.toString());
      return (
        appError: AppError(
          'Failed to send the video note.',
          code: error.response?.statusCode ?? 500,
        ),
        message: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora video note send failed: ' + error.toString());
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to send the video note.', code: 500),
        message: null,
      );
    }
  }

  Future<({AppError? appError, Map<String, dynamic>? message})> sendVoiceMessage({
    required String chatId,
    required String filePath,
    required String clientMessageId,
    int durationSeconds = 0,
    String? replyToMessageId,
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      final payload = await ZenoraApiClient.instance.sendVoiceMessage(
        roomId: roomId,
        filePath: filePath,
        clientMessageId: clientMessageId,
        durationSeconds: durationSeconds,
        replyToId: int.tryParse(replyToMessageId ?? '') ?? 0,
      );
      final message = _asMap(payload['message']);
      if (message.isEmpty) {
        throw const ZenoraApiException('ZenoraChat did not return the sent voice message.', 502);
      }
      return (appError: null, message: message);
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        message: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora voice message send failed: ' + error.message.toString());
      return (
        appError: AppError(
          'Failed to send the voice message.',
          code: error.response?.statusCode ?? 500,
        ),
        message: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora voice message send failed: ' + error.toString());
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to send the voice message.', code: 500),
        message: null,
      );
    }
  }

  Future<({AppError? appError, String? url})> uploadMedia(
      String sessionID, String filePath) async {
    try {
      final multipartFile = await MultipartFile.fromFile(filePath);
      final mediaData = FormData.fromMap({
        'file': multipartFile,
      });
      final response = await _dio.post(
        '/chats/media',
        data: mediaData,
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      debugPrint("upload media response: ${response.data}");

      return (
        appError: null,
        url: response.data['data']['mediaFileName'] as String?
      );
    } catch (e) {
      debugPrint('!!! Failed to upload media, ${e.toString()}');
      return (
        appError: AppError('Failed to upload media', code: 500),
        url: null
      );
    }
  }

  Future<({AppError? appError})> muteChat(
      String sessionID, String chatID, int muteUntil) async {
    try {
      final response = await _dio.post(
        '/chats/mute/:$chatID',
        data: {
          'duration': muteUntil,
        },
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      if (response.statusCode == 200) {
        return (appError: null);
      } else {
        return (
          appError: AppError('Failed to mute chat', code: response.statusCode)
        );
      }
    } catch (e) {
      debugPrint('!!! Failed to mute chat, ${e.toString()}');
      return (appError: AppError('Failed to mute chat', code: 500));
    }
  }

  Future<({AppError? appError})> unmuteChat(
      String sessionID, String chatID) async {
    try {
      final response = await _dio.post(
        '/chats/unmute/:$chatID',
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      if (response.statusCode == 200) {
        return (appError: null);
      } else {
        return (
          appError: AppError('Failed to unmute chat', code: response.statusCode)
        );
      }
    } catch (e) {
      debugPrint('!!! Failed to unmute chat, ${e.toString()}');
      return (appError: AppError('Failed to unmute chat', code: 500));
    }
  }

  // updateDraft
  Future<({AppError? appError})> updateDraft(
      String sessionID, String chatID, String draft) async {
    try {
      final response = await _dio.post(
        '/chats/draft/:$chatID',
        data: {
          'draft': draft,
        },
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      if (response.statusCode == 200) {
        return (appError: null);
      } else {
        return (
          appError:
              AppError('Failed to update draft', code: response.statusCode)
        );
      }
    } catch (e) {
      debugPrint('!!! Failed to update draft, ${e.toString()}');
      return (appError: AppError('Failed to update draft', code: 500));
    }
  }

  Future<({AppError? appError, String? draft})> getDraft(
      String sessionID, String userID, String chatID) async {
    try {
      final response = await _dio.get(
        '/chats/get-draft',
        queryParameters: {'userId': userID, 'chatId': chatID},
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      final draft = response.data['drafts'] as String;

      return (appError: null, draft: draft);
    } catch (e) {
      debugPrint('!!! Failed to get draft, ${e.toString()}');
      return (
        appError: AppError('Failed to get draft', code: 500),
        draft: null
      );
    }
  }

  Future<({AppError? appError})> filterGroup(
      String sessionID, String chatID) async {
    try {
      final response = await _dio.patch(
        '/chats/groups/filter/$chatID',
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      debugPrint("message: ${response.data['message']}");

      return (appError: null);
    } catch (e) {
      debugPrint('!!! Failed to filter $chatID, ${e.toString()}');
      return (appError: AppError('Failed to filter', code: 500));
    }
  }

  Future<({AppError? appError})> unFilterGroup(
      String sessionID, String chatID) async {
    try {
      final response = await _dio.patch(
        '/chats/groups/unfilter/$chatID',
        options: Options(headers: {'X-Session-Token': sessionID}),
      );

      debugPrint("message: ${response.data['message']}");

      return (appError: null);
    } catch (e) {
      debugPrint('!!! Failed to unFilter $chatID, ${e.toString()}');
      return (appError: AppError('Failed to unFilter', code: 500));
    }
  }

// TODO Implement Fetch Messages
}
