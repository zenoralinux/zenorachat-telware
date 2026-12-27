import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Native adapter for the group/channel profile and access contract exposed by
/// ZenoraChat Web. The server remains the final authority for every operation.
class ZenoraRoomProfileRepository {
  ZenoraRoomProfileRepository._();

  static final ZenoraRoomProfileRepository instance =
      ZenoraRoomProfileRepository._();

  final ZenoraApiClient _client = ZenoraApiClient.instance;

  /// Flags currently exposed and enforced by ZenoraChat's group permission API.
  /// Unknown/missing fields retain the server's permissive legacy default.
  static const Map<String, int> groupPermissionDefaults = <String, int>{
    'allow_messages': 1,
    'allow_photos': 1,
    'allow_videos': 1,
    'allow_voice': 1,
    'allow_video_notes': 1,
    'allow_music': 1,
    'allow_stickers': 1,
    'allow_gifs': 1,
    'allow_reactions': 1,
    'allow_forwards': 1,
    'allow_member_add': 1,
  };

  /// Converts the nested profile response into a complete, stable permission
  /// snapshot. Booleans, integers and numeric strings are accepted.
  static Map<String, int> groupPermissionsFromRoom(
    Map<String, dynamic> room,
  ) {
    final raw = _asMap(room['chat_permissions']);
    return groupPermissionDefaults.map((key, defaultValue) {
      final value = raw[key];
      if (value == null) return MapEntry(key, defaultValue);
      if (value == true) return MapEntry(key, 1);
      if (value == false) return MapEntry(key, 0);
      final parsed = value is num
          ? value.toInt()
          : int.tryParse(value.toString().trim());
      return MapEntry(key, parsed == null ? defaultValue : (parsed == 1 ? 1 : 0));
    });
  }

  /// Reads the server's normalized room-level emoji allowlist. An empty
  /// list is the intentional "all supported emojis" configuration.
  static List<String> reactionEmojiAllowlistFromRoom(
    Map<String, dynamic> room,
  ) {
    final permissions = _asMap(room['chat_permissions']);
    dynamic raw = room['reaction_emoji_allowlist'] ??
        permissions['reaction_emoji_allowlist'];
    if (raw == null || raw.toString().trim().isEmpty) {
      return const <String>[];
    }
    if (raw is String) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        throw const FormatException('The room reaction allowlist is malformed.');
      }
    }
    if (raw is! List) {
      throw const FormatException('The room reaction allowlist is malformed.');
    }
    final result = <String>[];
    for (final item in raw) {
      if (item is! String || item.trim().isEmpty) {
        throw const FormatException('The room reaction allowlist is malformed.');
      }
      final emoji = item.trim();
      if (!result.contains(emoji)) result.add(emoji);
      if (result.length > 64) {
        throw const FormatException('The room reaction allowlist is too large.');
      }
    }
    return List<String>.unmodifiable(result);
  }

  static bool reactionsEnabledFromRoom(Map<String, dynamic> room) {
    final permissions = _asMap(room['chat_permissions']);
    final raw =
        permissions['allow_reactions'] ?? room['allow_reactions'];
    if (raw == null) return true;
    if (raw == true || raw.toString().trim().toLowerCase() == 'true') {
      return true;
    }
    if (raw == false || raw.toString().trim().toLowerCase() == 'false') {
      return false;
    }
    return _asInt(raw, fallback: 1) == 1;
  }

  /// Normalizes the public room handle returned by room_profile_get.php.
  static String roomPublicUsername(Map<String, dynamic> profile) {
    return (profile['chat_id'] ?? '')
        .toString()
        .trim()
        .replaceFirst(RegExp(r'^@'), '');
  }

  /// Returns the public room bio/description without falling back to stale
  /// room-list metadata.
  static String roomBio(Map<String, dynamic> profile) {
    return (profile['bio'] ?? '').toString().trim();
  }

  /// Uses the authoritative profile count when present and falls back only
  /// when an older response omits member_count.
  static int roomMemberCount(
    Map<String, dynamic> profile, {
    int fallback = 0,
  }) {
    final raw = profile['member_count'];
    if (raw == null) return fallback;
    return int.tryParse(raw.toString()) ?? fallback;
  }

  Future<Map<String, dynamic>> fetchRoomProfile({
    required int roomId,
  }) {
    return _client.fetchRoomProfile(roomId: roomId);
  }

  Future<Map<String, dynamic>> updateRoomProfile({
    required int roomId,
    required String name,
    required String chatId,
    required String bio,
    File? avatar,
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) {
    return _client.updateRoomProfile(
      roomId: roomId,
      name: name,
      chatId: chatId,
      bio: bio,
      avatar: avatar,
      onSendProgress: onSendProgress,
    );
  }

  /// Loads the full group/channel photo gallery. The response is privacy- and
  /// membership-filtered by the Web API; client-side state is never trusted.
  Future<List<Map<String, dynamic>>> fetchRoomProfilePhotos(int roomId) async {
    if (roomId <= 0) throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    final response = await _client.dio.get(
      'room_profile_photos_list.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_PHOTOS_LOAD_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return _listOfMaps(payload['photos']);
  }

  /// Uploads a cropped photo into the room gallery. The Web API atomically
  /// promotes the new image to the canonical room avatar.
  Future<List<Map<String, dynamic>>> uploadRoomProfilePhoto(
    int roomId,
    File file, {
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    if (roomId <= 0) throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    if (!await file.exists() || await file.length() <= 0) {
      throw const ZenoraApiException('The selected photo is empty.', 422);
    }
    final csrf = await _client.getCsrfToken();
    final response = await _client.dio.post(
      'room_profile_photos_upload.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'photo': await MultipartFile.fromFile(
          file.path,
          filename: file.uri.pathSegments.isEmpty
              ? 'room-profile-photo.jpg'
              : file.uri.pathSegments.last,
        ),
      }),
      options: Options(headers: <String, String>{'X-CSRF-Token': csrf}),
      onSendProgress: onSendProgress,
    );
    final payload = _asMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_PHOTO_UPLOAD_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    ZenoraApiClient.invalidateAvatarCache();
    return _listOfMaps(payload['photos']);
  }

  Future<void> setRoomProfilePhotoAsCurrent(int roomId, int photoId) =>
      _postRoomPhotoAction('room_profile_photos_set_current.php', roomId, photoId);

  Future<void> deleteRoomProfilePhoto(int roomId, int photoId) =>
      _postRoomPhotoAction('room_profile_photos_delete.php', roomId, photoId);

  Future<void> _postRoomPhotoAction(String endpoint, int roomId, int photoId) async {
    if (roomId <= 0 || photoId <= 0) {
      throw const ZenoraApiException('ROOM_PROFILE_PHOTO_ID_INVALID', 422);
    }
    final csrf = await _client.getCsrfToken();
    final response = await _client.dio.post(
      endpoint,
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'photo_id': photoId,
      }),
      options: Options(headers: <String, String>{'X-CSRF-Token': csrf}),
    );
    final payload = _asMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_PHOTO_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    ZenoraApiClient.invalidateAvatarCache();
  }

  Future<Map<String, dynamic>> updateVisibility({
    required int roomId,
    required String visibility,
    required String chatId,
  }) {
    return _client.updateRoomVisibility(
      roomId: roomId,
      visibility: visibility,
      chatId: chatId,
    );
  }

  Future<Map<String, dynamic>> updateGroupPermissions({
    required int roomId,
    required Map<String, int> permissions,
  }) {
    return _client.updateRoomChatPermissions(
      roomId: roomId,
      permissions: permissions,
    );
  }

  Future<Map<String, dynamic>> updateReactionSettings({
    required int roomId,
    required bool enabled,
    required List<String> allowedEmojis,
  }) {
    return _client.updateRoomReactionSettings(
      roomId: roomId,
      enabled: enabled,
      allowedEmojis: allowedEmojis,
    );
  }

  /// Checks a candidate public room username against the server's canonical
  /// uniqueness and validation rules. The server remains authoritative.
  Future<Map<String, dynamic>> checkPublicUsername({
    required int roomId,
    required String username,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }

    final normalized = normalizePublicUsername(username);
    if (!isValidPublicUsername(normalized)) {
      return <String, dynamic>{
        'ok': true,
        'valid': false,
        'available': false,
        'error': 'USERNAME_INVALID',
      };
    }

    try {
      final response = await _client.dio.get(
        'room_username_check.php',
        queryParameters: <String, dynamic>{
          'room_id': roomId,
          'username': normalized,
        },
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asMap(response.data);
      if (payload['ok'] != true) {
        throw ZenoraApiException(
          (payload['error'] ?? 'USERNAME_CHECK_UNAVAILABLE').toString(),
          response.statusCode ?? 502,
        );
      }
      return payload;
    } on DioException catch (error) {
      final payload = _asMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'USERNAME_CHECK_UNAVAILABLE').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Loads active invite links and the pending-request badge from one
  /// authoritative response. Revoked bearer tokens are never re-exposed.
  Future<ZenoraRoomInviteLinksSnapshot> fetchInviteLinksSnapshot({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    try {
      final response = await _client.dio.get(
        'room_invites.php',
        queryParameters: <String, dynamic>{'room_id': roomId},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asMap(response.data);
      if (payload['ok'] != true || payload['invites'] is! List) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_INVITES_FETCH_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      return ZenoraRoomInviteLinksSnapshot.fromJson(payload);
    } on DioException catch (error) {
      final payload = _asMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_INVITES_FETCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Backward-compatible convenience API for existing invite-link callers.
  Future<List<Map<String, dynamic>>> fetchInviteLinks({
    required int roomId,
  }) async {
    return (await fetchInviteLinksSnapshot(roomId: roomId)).invites;
  }

  Future<Map<String, dynamic>> createInviteLink({
    required int roomId,
    String label = '',
    int expiresInDays = 0,
    int usageLimit = 0,
    bool requiresApproval = false,
  }) async {
    if (roomId <= 0 ||
        !const <int>{0, 1, 7, 30, 365}.contains(expiresInDays) ||
        usageLimit < 0 ||
        usageLimit > 100000) {
      throw const ZenoraApiException('INVITE_OPTIONS_INVALID', 422);
    }

    final payload = await _client.postRoomManagementForm(
      'room_invites.php',
      <String, dynamic>{
        'action': 'create',
        'room_id': roomId,
        'label': label.trim(),
        'expires_in_days': expiresInDays,
        'usage_limit': usageLimit,
        'requires_approval': requiresApproval ? 1 : 0,
      },
    );
    final invite = _asMap(payload['invite']);
    if (invite.isEmpty ||
        !isValidInviteToken((invite['token'] ?? '').toString())) {
      throw const ZenoraApiException('INVITE_TOKEN_MISSING', 502);
    }
    return invite;
  }

  Future<void> revokeInviteLink({
    required int roomId,
    required int inviteId,
  }) async {
    if (roomId <= 0 || inviteId <= 0) {
      throw const ZenoraApiException('INVITE_ID_REQUIRED', 422);
    }

    await _client.postRoomManagementForm(
      'room_invites.php',
      <String, dynamic>{
        'action': 'revoke',
        'room_id': roomId,
        'invite_id': inviteId,
      },
    );
  }


  /// The Web endpoint uses an ascending after_id cursor, not before_id.
  Future<ZenoraRoomJoinRequestPage> fetchJoinRequests({
    required int roomId,
    int afterId = 0,
    int limit = 30,
  }) async {
    if (roomId <= 0 || afterId < 0 || limit < 10 || limit > 100) {
      throw const ZenoraApiException('JOIN_REQUEST_QUERY_INVALID', 422);
    }
    try {
      final response = await _client.dio.get(
        'room_join_requests.php',
        queryParameters: <String, dynamic>{
          'room_id': roomId,
          'limit': limit,
          'after_id': afterId,
        },
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asMap(response.data);
      if (payload['ok'] != true || payload['requests'] is! List) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_JOIN_REQUESTS_FETCH_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      return ZenoraRoomJoinRequestPage.fromJson(payload);
    } on DioException catch (error) {
      final payload = _asMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_JOIN_REQUESTS_FETCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  Future<Map<String, dynamic>> decideJoinRequest({
    required int roomId,
    required int requestId,
    required String decision,
  }) async {
    if (roomId <= 0 ||
        requestId <= 0 ||
        !const <String>{'approve', 'decline'}.contains(decision)) {
      throw const ZenoraApiException('JOIN_REQUEST_DECISION_INVALID', 422);
    }
    final payload = await _client.postRoomManagementForm(
      'room_join_requests.php',
      <String, dynamic>{
        'room_id': roomId,
        'request_id': requestId,
        'decision': decision,
      },
    );
    if (payload['ok'] != true ||
        (payload['decision'] ?? '').toString() != decision) {
      throw ZenoraApiException(
        (payload['error'] ?? 'JOIN_REQUEST_DECISION_FAILED').toString(),
        502,
      );
    }
    return payload;
  }

  /// The Web contract offers only groups owned by the channel owner. Existing
  /// stale links are returned so they can be disconnected safely.
  Future<ZenoraChannelGroupLinksSnapshot> fetchChannelGroupLinks({
    required int channelRoomId,
  }) async {
    if (channelRoomId <= 0) {
      throw const ZenoraApiException('CHANNEL_REQUIRED', 422);
    }
    try {
      final response = await _client.dio.get(
        'channel_group_link_get.php',
        queryParameters: <String, dynamic>{'channel_room_id': channelRoomId},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asMap(response.data);
      if (payload['ok'] != true ||
          _asInt(payload['channel_room_id']) != channelRoomId ||
          payload['groups'] is! List) {
        throw ZenoraApiException(
          (payload['error'] ?? 'CHANNEL_GROUP_LINK_GET_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      return ZenoraChannelGroupLinksSnapshot.fromJson(payload);
    } on DioException catch (error) {
      final payload = _asMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'CHANNEL_GROUP_LINK_GET_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  Future<Map<String, dynamic>> updateChannelGroupLink({
    required int channelRoomId,
    required int groupRoomId,
  }) async {
    if (channelRoomId <= 0 || groupRoomId < 0) {
      throw const ZenoraApiException('CHANNEL_GROUP_LINK_INVALID_INPUT', 422);
    }
    final payload = await _client.postRoomManagementForm(
      'channel_group_link_update.php',
      <String, dynamic>{
        'channel_room_id': channelRoomId,
        'group_room_id': groupRoomId,
      },
    );
    final connected = _asBool(payload['connected']);
    if (payload['ok'] != true ||
        _asInt(payload['channel_room_id']) != channelRoomId ||
        connected != (groupRoomId > 0)) {
      throw ZenoraApiException(
        (payload['error'] ?? 'CHANNEL_GROUP_LINK_UPDATE_FAILED').toString(),
        502,
      );
    }
    return payload;
  }

  /// Leaves the signed-in user's membership through Zenora's room_leave.php.
  /// A per-request operation ID makes a retried request idempotent on the server.
  Future<Map<String, dynamic>> leaveRoom({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }

    final payload = await _client.postRoomManagementForm(
      'room_leave.php',
      <String, dynamic>{
        'room_id': roomId,
        'operation_id': const Uuid().v4(),
      },
    );
    final result = _asMap(payload['result']);
    final operation = (result['operation'] ?? '').toString();
    if (_asInt(result['room_id']) != roomId ||
        !const <String>{'leave', 'already_left'}.contains(operation) ||
        (result['scope'] ?? '').toString() != 'me') {
      throw const ZenoraApiException('ROOM_LEAVE_RESPONSE_INVALID', 502);
    }
    return payload;
  }

  /// Deletes a room only after the user confirms its exact current server name.
  Future<void> deleteRoom({
    required int roomId,
    required String confirmationName,
  }) async {
    if (roomId <= 0 || confirmationName.trim().isEmpty) {
      throw const ZenoraApiException('ROOM_CONFIRMATION_REQUIRED', 422);
    }
    final payload = await _client.postRoomManagementForm(
      'room_delete.php',
      <String, dynamic>{
        'room_id': roomId,
        'confirmation_name': confirmationName.trim(),
      },
    );
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_DELETE_FAILED').toString(),
        502,
      );
    }
  }

  /// Zenora issues a 48-character hexadecimal bearer token for each link.
  /// Reject malformed tokens instead of constructing a non-functional URL.
  static bool isValidInviteToken(String token) {
    final value = token.trim();
    return value.length == 48 &&
        RegExp(r'^[a-f0-9]+', caseSensitive: false).stringMatch(value) == value;
  }

  /// Matches the Web app's ?joinchat=<bearer-token> URL format.
  String buildInviteUrl(String token) {
    final normalized = token.trim();
    if (!isValidInviteToken(normalized)) return '';
    return Uri.parse(_client.webBaseUrl)
        .replace(queryParameters: <String, String>{'joinchat': normalized})
        .toString();
  }

  static String normalizePublicUsername(String value) {
    return value.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
  }

  /// Matches room_public_username_is_valid() in the Web API.
  static bool isValidPublicUsername(String value) {
    final username = normalizePublicUsername(value);
    return RegExp(r'^[a-z][a-z0-9_]{3,31}$').hasMatch(username) &&
        !username.endsWith('_');
  }

  /// Profile editing is intentionally separate from full room management.
  ///
  /// Newer Web responses expose can_manage_info for the Telegram-style
  /// Change Info admin right. can_manage remains a valid grant for owners
  /// and the main site administrator, and is retained for compatibility with
  /// Web deployments that have not yet added can_manage_info.
  static bool canEditRoomInfo(Map<String, dynamic> room) {
    final myPermissions = _asMap(room['my_permissions']);
    return _asInt(room['can_manage']) == 1 ||
        _asInt(room['can_manage_info']) == 1 ||
        _asInt(myPermissions['can_manage_info']) == 1;
  }

  /// Full owner/site-admin management. This is required by visibility and
  /// group-default-permission APIs; delegated Change Info does not imply it.
  static bool canManageRoom(Map<String, dynamic> room) {
    return _asInt(room['can_manage']) == 1;
  }

  /// The visibility endpoint currently uses room_user_can_manage().
  static bool canManageVisibility(Map<String, dynamic> room) {
    return canManageRoom(room);
  }

  /// room_chat_permissions_update.php is group-only and currently requires
  /// full room management, not merely the Change Info right.
  static bool canEditGroupPermissions(Map<String, dynamic> room) {
    return (room['type'] ?? '').toString() == 'group' &&
        canManageRoom(room);
  }

  /// Administering other administrators is a separate delegated capability.
  static bool canManageAdmins(Map<String, dynamic> room) {
    final permissions = _asMap(room['my_permissions']);
    return _asInt(permissions['can_manage_admins']) == 1;
  }

  /// The linked-discussion API is owner-scoped: both the channel and candidate
  /// groups must belong to the signed-in user.
  static bool canManageChannelDiscussion(
    Map<String, dynamic> room,
    int currentUserId,
  ) {
    return (room['type'] ?? '').toString().toLowerCase() == 'channel' &&
        currentUserId > 0 &&
        canManageRoom(room) &&
        _asInt(room['owner_user_id']) == currentUserId;
  }

  /// Only owner/site-admin managed groups and channels can be deleted.
  static bool canDeleteRoom(Map<String, dynamic> room) {
    final type = (room['type'] ?? '').toString().toLowerCase();
    return const <String>{'group', 'channel'}.contains(type) &&
        canManageRoom(room);
  }

  /// Determines whether the Telegram-style management home has at least one
  /// independently authorized section. This deliberately does not equate
  /// Change Info with administrator management or Recent Actions access.
  static bool canOpenManagementHome(Map<String, dynamic> room) {
    final permissions = _asMap(room['my_permissions']);
    final isRecentActionsAdmin =
        _asInt(permissions['is_super']) == 1 ||
        (_asInt(permissions['is_room_admin']) == 1 &&
            _asInt(room['is_member']) == 1 &&
            _asInt(room['is_banned']) != 1);
    return canEditRoomInfo(room) ||
        canManageRoom(room) ||
        canManageAdmins(room) ||
        isRecentActionsAdmin;
  }

  /// Mirrors the current Web add-member policy:
  /// explicit invite permission can add to group/channel; ordinary active group
  /// members can add only while allow_member_add is enabled and they are not banned.
  static bool canAddMembers(Map<String, dynamic> room) {
    final permissions = _asMap(room['my_permissions']);
    final chatPermissions = _asMap(room['chat_permissions']);

    // The Web policy treats only super users as membership-independent.
    if (_asInt(permissions['is_super']) == 1) return true;

    final isMember = _asInt(room['is_member']) == 1;
    final isBanned = _asInt(room['is_banned']) == 1;
    if (!isMember || isBanned) return false;

    if (_asInt(permissions['can_invite_users']) == 1) return true;

    final isGroup = (room['type'] ?? '').toString() == 'group';
    final memberAddEnabled =
        _asInt(chatPermissions['allow_member_add'], fallback: 1) == 1;
    return isGroup && memberAddEnabled;
  }

  static int memberCount(Map<String, dynamic> room) {
    return _asInt(room['member_count']);
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item),
      );
    }
    return <String, dynamic>{};
  }

  static int? _asNullableInt(dynamic value) {
    final parsed = int.tryParse((value ?? '').toString());
    return parsed == null || parsed <= 0 ? null : parsed;
  }

  static bool _asBool(dynamic value) {
    if (value == true) return true;
    if (value == false || value == null) return false;
    return const <String>{'1', 'true', 'yes'}
        .contains(value.toString().trim().toLowerCase());
  }

  static List<Map<String, dynamic>> _listOfMaps(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.whereType<Map>().map(_asMap).toList(growable: false);
  }

  static int _asInt(dynamic value, {int fallback = 0}) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? fallback;
  }
}

class ZenoraRoomInviteLinksSnapshot {
  final List<Map<String, dynamic>> invites;
  final int pendingRequests;
  final String visibility;

  const ZenoraRoomInviteLinksSnapshot({
    required this.invites,
    required this.pendingRequests,
    required this.visibility,
  });

  factory ZenoraRoomInviteLinksSnapshot.fromJson(Map<String, dynamic> json) {
    return ZenoraRoomInviteLinksSnapshot(
      invites: ZenoraRoomProfileRepository._listOfMaps(json['invites']),
      pendingRequests:
          ZenoraRoomProfileRepository._asInt(json['pending_requests']),
      visibility: (json['visibility'] ?? 'private').toString(),
    );
  }
}

class ZenoraRoomJoinRequestPage {
  final List<Map<String, dynamic>> requests;
  final int total;
  final bool hasMore;
  final int? nextCursor;

  const ZenoraRoomJoinRequestPage({
    required this.requests,
    required this.total,
    required this.hasMore,
    required this.nextCursor,
  });

  factory ZenoraRoomJoinRequestPage.fromJson(Map<String, dynamic> json) {
    return ZenoraRoomJoinRequestPage(
      requests: ZenoraRoomProfileRepository._listOfMaps(json['requests']),
      total: ZenoraRoomProfileRepository._asInt(json['total']),
      hasMore: ZenoraRoomProfileRepository._asBool(json['has_more']),
      nextCursor:
          ZenoraRoomProfileRepository._asNullableInt(json['next_cursor']),
    );
  }
}

class ZenoraChannelGroupLinksSnapshot {
  final Map<String, dynamic>? linkedGroup;
  final List<Map<String, dynamic>> groups;

  const ZenoraChannelGroupLinksSnapshot({
    required this.linkedGroup,
    required this.groups,
  });

  factory ZenoraChannelGroupLinksSnapshot.fromJson(Map<String, dynamic> json) {
    final rawLinkedGroup = json['linked_group'];
    return ZenoraChannelGroupLinksSnapshot(
      linkedGroup: rawLinkedGroup is Map
          ? ZenoraRoomProfileRepository._asMap(rawLinkedGroup)
          : null,
      groups: ZenoraRoomProfileRepository._listOfMaps(json['groups']),
    );
  }
}
