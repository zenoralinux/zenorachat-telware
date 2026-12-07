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

class ChatRemoteRepository {
  final Dio _dio;
  final Map<String, Uint8List> _roomListAvatarCache = <String, Uint8List>{};

  ChatRemoteRepository({required Dio dio}) : _dio = dio;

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
              isOnline: _asBool(row['is_online']),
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
            ? 'پیام های ذخیره شده'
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
          description: (row['bio'] ?? row['room_bio'] ?? '').toString(),
          lastMessageTimestamp: lastMessage?.timestamp,
          isArchived: _asBool(row['is_archived']),
          isMuted: _asBool(row['is_muted']),
          draft: (row['draft'] ?? '').toString().isEmpty
              ? null
              : (row['draft'] ?? '').toString(),
          isMentioned: _asInt(row['unread_mentions']) > 0 ||
              _asInt(row['unread_replies']) > 0,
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
          onlineMemberCount: _asInt(row['online_member_count']),
          typingText: (row['typing_text'] ?? '').toString(),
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

  /// Searches the authenticated Zenora directory for destinations that can
  /// receive forwarded messages. Results are mapped into the same ChatModel
  /// and UserModel types used by the existing conversation list.
  Future<({
    List<ChatModel> chats,
    List<ChatModel> rooms,
    List<UserModel> users,
  })> searchForwardDestinations({
    required String query,
    required String currentUserId,
    required bool isAdmin,
    required List<ChatModel> cachedChats,
  }) async {
    final client = ZenoraApiClient.instance;
    final payload = await client.searchDirectory(
      query: query,
      scope: 'all',
      limit: 30,
    );
    final results = _asMap(payload['results']);
    final cachedById = <String, ChatModel>{
      for (final chat in cachedChats)
        if (chat.id != null && chat.id!.isNotEmpty) chat.id!: chat,
    };

    final chats = <ChatModel>[];
    for (final value in _asList(results['chats'])) {
      final row = _asMap(value);
      final id = (row['id'] ?? '').toString();
      if (id.isEmpty || id == '0') continue;
      final cached = cachedById[id];
      if (cached != null) {
        if (!cached.blockedByMe && !cached.blockedMe) chats.add(cached);
        continue;
      }

      final rawType = (row['type'] ?? 'dm').toString().toLowerCase();
      final isSaved = rawType == 'saved';
      final peerId = (row['other_user_id'] ?? '').toString();
      final name = (row['name'] ?? '').toString().trim();
      final avatarPath =
          (row['avatar_path'] ?? row['avatar_url'] ?? '').toString();
      final avatar = client.avatarThumbnailUrl(avatarPath);
      final userIds = peerId.isNotEmpty && peerId != '0'
          ? <String>[currentUserId, peerId]
          : <String>[currentUserId];
      chats.add(ChatModel(
        id: id,
        title: name.isEmpty ? 'Chat' : name,
        userIds: userIds,
        type: isSaved ? ChatType.private : ChatType.getType(rawType),
        messages: <MessageModel>[],
        photo: avatar.isEmpty ? null : avatar,
        isVerified: _asBool(row['is_verified']),
      ));
    }

    final rooms = <ChatModel>[];
    for (final value in _asList(results['rooms'])) {
      final row = _asMap(value);
      final id = (row['id'] ?? '').toString();
      if (id.isEmpty || id == '0') continue;
      final isMember = _asBool(row['is_member']);
      final isOwner =
          (row['owner_user_id'] ?? '').toString() == currentUserId;
      // The forward API rejects unjoined public rooms for ordinary users.
      if (!isMember && !isOwner && !isAdmin) continue;

      final cached = cachedById[id];
      if (cached != null) {
        if (!cached.blockedByMe && !cached.blockedMe) rooms.add(cached);
        continue;
      }

      final name = (row['name'] ?? '').toString().trim();
      final rawType = (row['type'] ?? 'group').toString().toLowerCase();
      final avatarPath = (row['avatar_path'] ?? '').toString();
      final avatar = client.avatarThumbnailUrl(avatarPath);
      rooms.add(ChatModel(
        id: id,
        title: name.isEmpty ? 'Chat' : name,
        userIds: <String>[currentUserId],
        type: ChatType.getType(rawType),
        messages: <MessageModel>[],
        photo: avatar.isEmpty ? null : avatar,
        memberCount: _asInt(row['member_count']),
        isVerified: _asBool(row['is_verified']),
        canSendMessages: isMember || isOwner || isAdmin,
      ));
    }

    final existingDmPeerIds = <String>{
      for (final chat in cachedChats)
        if (chat.type == ChatType.private && chat.userIds.length > 1)
          ...chat.userIds.where((id) => id != currentUserId),
      for (final chat in chats)
        if (chat.type == ChatType.private && chat.userIds.length > 1)
          ...chat.userIds.where((id) => id != currentUserId),
    };
    final users = <UserModel>[];
    for (final value in _asList(results['users'])) {
      final row = _asMap(value);
      final id = (row['id'] ?? '').toString();
      if (id.isEmpty || id == '0' || id == currentUserId) continue;
      if (_asBool(row['blocked_by_me']) ||
          _asBool(row['blocked_me']) ||
          existingDmPeerIds.contains(id)) {
        continue;
      }
      users.add(_zenoraUser(
        id: id,
        username: (row['username'] ?? '').toString(),
        displayName: (row['display_name'] ?? '').toString(),
        avatar: (row['avatar_path'] ?? '').toString(),
        isOnline: false,
        client: client,
      ));
    }

    return (chats: chats, rooms: rooms, users: users);
  }

  UserModel _zenoraUser({
    required String id,
    required String username,
    required String displayName,
    required String avatar,
    required bool isOnline,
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
      status: isOnline ? 'online' : 'offline',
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
    final messageId = _asInt(row['last_message_id']);
    if (messageId <= 0) return null;

    final rawSenderId = (row['last_message_sender_user_id'] ?? '').toString();
    final senderId = rawSenderId.isEmpty || rawSenderId == '0'
        ? currentUserId
        : rawSenderId;
    final peerId = (row['other_user_id'] ?? '').toString();
    final otherLastReadId = _asInt(row['other_last_read_id']);
    final userStates = <String, MessageState>{};
    if (peerId.isNotEmpty && peerId != '0' && senderId == currentUserId) {
      userStates[peerId] = otherLastReadId >= messageId
          ? MessageState.read
          : MessageState.sent;
    }
    final body = (row['last_message_body'] ?? '').toString();
    final kind = (row['last_message_media_kind'] ?? 'text').toString().toLowerCase();
    final preview = _asMap(row['last_message_preview']);
    final rawMediaUrl = _firstNonEmpty(<dynamic>[
      preview['chat_list_thumbnail_url'],
      preview['chat_thumbnail_url'],
      preview['preview_url'],
      preview['thumbnail_url'],
      preview['url'],
      preview['media_url'],
    ]);
    final mediaUrl = client.resolvePublicUrl(rawMediaUrl);

    String contentType;
    switch (kind) {
      case 'photo':
      case 'image':
        contentType = 'image';
        break;
      case 'gif':
        contentType = 'GIF';
        break;
      case 'sticker':
        contentType = 'sticker';
        break;
      case 'voice':
      case 'music':
      case 'audio':
        contentType = 'audio';
        break;
      case 'video':
      case 'video_note':
        contentType = 'video';
        break;
      case 'document':
      case 'file':
        contentType = 'file';
        break;
      default:
        contentType = 'text';
    }

    final displayBody = body.isNotEmpty
        ? body
        : switch (contentType) {
            'image' => 'Photo',
            'GIF' => 'GIF',
            'sticker' => 'Sticker',
            'audio' => kind == 'music' ? 'Music' : 'Voice message',
            'video' => 'Video',
            'file' => 'File',
            _ => '',
          };

    final MessageContent content = switch (contentType) {
      'image' => ImageContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          fileName: displayBody,
          caption: displayBody,
        ),
      'GIF' => GIFContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          fileName: displayBody,
        ),
      'sticker' => StickerContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          fileName: displayBody,
        ),
      'audio' => AudioContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          downloadUrl: client.mediaDownloadUrl(row['stored_name']),
          fileName: displayBody,
          duration: _asInt(row['media_duration'] ?? row['upload_media_duration']),
          isMusic: kind == 'music',
        ),
      'video' => VideoContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          fileName: displayBody,
        ),
      'file' => DocumentContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          fileName: displayBody,
        ),
      _ => TextContent(displayBody),
    };

    return MessageModel(
      id: messageId.toString(),
      senderId: senderId,
      messageType: MessageType.normal,
      messageContentType: MessageContentType.getType(contentType),
      content: content,
      timestamp: _asDate(row['last_message_time']) ?? DateTime.now(),
      userStates: userStates,
      isPinned: _asBool(row['last_message_is_pinned']),
      parentMessage: null,
      isForward: false,
      isAnnouncement: false,
      isEdited: false,
    );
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
        bool hasMoreOlder,
        String? oldestMessageId,
      })> loadOldMsgs({
    required String sessionId,
    required String chatId,
    int count = 20,
    String pageMsgId = '',
    int? afterMessageId,
    int? aroundMessageId,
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
      );
      final rows = payload['messages'] as List<dynamic>;
      final senderUsers = <String, UserModel>{};
      final messages = <MessageModel>[];

      for (final value in rows) {
        final row = _asMap(value);
        final messageId = _asInt(row['id']);
        if (messageId <= 0) continue;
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
          editVersion: _asInt(row['edit_version']) > 0
              ? _asInt(row['edit_version'])
              : 1,
          sourceRoomId: _asInt(row['room_id']) > 0
              ? _asInt(row['room_id'])
              : null,
          forwardedFromMessageId:
              forwardedFromId > 0 ? forwardedFromId : null,
          forwardedFromType: _firstNonEmpty(<dynamic>[
            row['forwarded_from_type'],
          ]).isEmpty
              ? null
              : _firstNonEmpty(<dynamic>[row['forwarded_from_type']]),
          forwardedFromSourceRoomId:
              _asInt(row['forwarded_from_source_room_id']) > 0
                  ? _asInt(row['forwarded_from_source_room_id'])
                  : null,
          forwardedFromSourceRoomType:
              _firstNonEmpty(<dynamic>[
                row['forwarded_from_source_room_type'],
              ]).isEmpty
                  ? null
                  : _firstNonEmpty(<dynamic>[
                      row['forwarded_from_source_room_type'],
                    ]),
          forwardedFromSourceRoomName:
              _firstNonEmpty(<dynamic>[
                row['forwarded_from_source_room_name'],
              ]).isEmpty
                  ? null
                  : _firstNonEmpty(<dynamic>[
                      row['forwarded_from_source_room_name'],
                    ]),
          forwardedFromSourceRoomChatId:
              _firstNonEmpty(<dynamic>[
                row['forwarded_from_source_room_chat_id'],
              ]).isEmpty
                  ? null
                  : _firstNonEmpty(<dynamic>[
                      row['forwarded_from_source_room_chat_id'],
                    ]),
          forwardedFromUserId: _asInt(row['forwarded_from_user_id']) > 0
              ? _asInt(row['forwarded_from_user_id']).toString()
              : null,
          forwardedFromDisplayName:
              _firstNonEmpty(<dynamic>[
                row['forwarded_from_display_name'],
              ]).isEmpty
                  ? null
                  : _firstNonEmpty(<dynamic>[
                      row['forwarded_from_display_name'],
                    ]),
          forwardedFromUsername: _firstNonEmpty(<dynamic>[
            row['forwarded_from_username'],
          ]).isEmpty
              ? null
              : _firstNonEmpty(<dynamic>[row['forwarded_from_username']]),
          forwardedFromAvatarPath: _firstNonEmpty(<dynamic>[
            row['forwarded_from_avatar_path'],
          ]).isEmpty
              ? null
              : _firstNonEmpty(<dynamic>[row['forwarded_from_avatar_path']]),
          forwardedFromIsVerified:
              _asBool(row['forwarded_from_is_verified']),
        ));
      }

      await _loadRoomListAvatars(<ChatModel>[], senderUsers.values);
      final pagination = _asMap(payload['pagination']);
      final oldestId = _asInt(pagination['oldest_id']);
      return (
        appError: null,
        messages: messages,
        users: senderUsers,
        hasMoreOlder: _asBool(pagination['has_older']),
        oldestMessageId: oldestId > 0 ? oldestId.toString() : null,
      );
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        hasMoreOlder: false,
        oldestMessageId: null,
      );
    } on DioException catch (error) {
      debugPrint('Zenora text history request failed: ${error.message}');
      return (
        appError: AppError('Failed to fetch ZenoraChat messages.', code: error.response?.statusCode ?? 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        hasMoreOlder: false,
        oldestMessageId: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora text history mapping failed: $error');
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to fetch ZenoraChat messages.', code: 500),
        messages: <MessageModel>[],
        users: <String, UserModel>{},
        hasMoreOlder: false,
        oldestMessageId: null,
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

  Future<({AppError? appError, String? roomId})> openDirectMessage({
    required String otherUserId,
  }) async {
    try {
      final parsedUserId = int.tryParse(otherUserId);
      if (parsedUserId == null || parsedUserId <= 0) {
        throw const ZenoraApiException('Invalid direct-message recipient.', 422);
      }
      final payload = await ZenoraApiClient.instance.openDirectMessage(
        otherUserId: parsedUserId,
      );
      return (appError: null, roomId: (payload['room_id'] ?? '').toString());
    } on ZenoraApiException catch (error) {
      return (appError: AppError(error.message, code: error.statusCode ?? 500), roomId: null);
    } on DioException catch (error) {
      final body = error.response?.data;
      final serverError = body is Map
          ? (body['error'] ?? 'DM_OPEN_FAILED').toString()
          : 'DM_OPEN_FAILED';
      return (
        appError: AppError(serverError, code: error.response?.statusCode ?? 500),
        roomId: null,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora DM open failed: ' + error.toString());
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to open ZenoraChat conversation.', code: 500),
        roomId: null,
      );
    }
  }

  /// Forwards already-synced server messages without re-uploading their media.
  /// The backend copies original upload and album attachment relations.
  Future<({AppError? appError, int forwardedCount})> forwardMessages({
    required String targetChatId,
    required List<MessageModel> messages,
  }) async {
    var forwardedCount = 0;
    try {
      final targetRoomId = int.tryParse(targetChatId);
      if (targetRoomId == null || targetRoomId <= 0 || messages.isEmpty) {
        throw const ZenoraApiException('A valid destination and messages are required.', 422);
      }
      final sourceRoomIds = messages
          .map((message) => message.sourceRoomId)
          .whereType<int>()
          .where((id) => id > 0)
          .toSet();
      if (sourceRoomIds.length != 1 ||
          messages.any((message) => message.sourceRoomId == null)) {
        throw const ZenoraApiException(
          'Selected messages must belong to the same Zenora conversation.',
          422,
        );
      }
      final sourceRoomId = sourceRoomIds.single;
      final selectedIds = messages
          .map((message) => int.tryParse(message.id ?? '') ?? 0)
          .toList();
      if (selectedIds.any((id) => id <= 0)) {
        throw const ZenoraApiException(
          'Wait until the selected messages finish syncing before forwarding.',
          409,
        );
      }
      final uniqueIds = selectedIds.toSet().toList()..sort();
      if (uniqueIds.length != selectedIds.length) {
        throw const ZenoraApiException('The forwarding selection contains duplicates.', 422);
      }
      // messages_bulk_forward.php accepts at most 50 IDs. Reject a larger
      // selection as one operation instead of splitting it into independent
      // transactions that can silently leave a partially forwarded batch.
      if (uniqueIds.length > 50) {
        throw const ZenoraApiException(
          'You can forward up to 50 messages at a time.',
          422,
        );
      }

      final client = ZenoraApiClient.instance;
      if (uniqueIds.length == 1 || sourceRoomId == targetRoomId) {
        for (final messageId in uniqueIds) {
          await client.forwardMessage(
            messageId: messageId,
            targetRoomId: targetRoomId,
          );
          forwardedCount++;
        }
      } else {
        final payload = await client.forwardMessages(
          sourceRoomId: sourceRoomId,
          targetRoomId: targetRoomId,
          messageIds: uniqueIds,
        );
        forwardedCount = (payload['ids'] as List).length;
      }
      return (appError: null, forwardedCount: forwardedCount);
    } on ZenoraApiException catch (error) {
      return (
        appError: AppError(error.message, code: error.statusCode ?? 500),
        forwardedCount: forwardedCount,
      );
    } on DioException catch (error) {
      final body = error.response?.data;
      final serverError = body is Map
          ? (body['error'] ?? 'MESSAGE_FORWARD_FAILED').toString()
          : 'MESSAGE_FORWARD_FAILED';
      debugPrint('Zenora message forward failed: ' + error.message.toString());
      return (
        appError: AppError(serverError, code: error.response?.statusCode ?? 500),
        forwardedCount: forwardedCount,
      );
    } catch (error, stackTrace) {
      debugPrint('Zenora message forward failed: ' + error.toString());
      debugPrint(stackTrace.toString());
      return (
        appError: AppError('Failed to forward ZenoraChat messages.', code: 500),
        forwardedCount: forwardedCount,
      );
    }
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
  }) async {
    try {
      final roomId = int.tryParse(chatId);
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('Invalid Zenora conversation identifier.', 422);
      }
      await ZenoraApiClient.instance.markRoomRead(roomId: roomId, lastReadId: lastReadId);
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
