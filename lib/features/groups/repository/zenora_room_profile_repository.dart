import 'dart:io';

import 'package:dio/dio.dart';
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

  /// Lists active invite links. The API intentionally redacts bearer tokens
  /// that the server cannot safely recover from encrypted storage.
  Future<List<Map<String, dynamic>>> fetchInviteLinks({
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
      return (payload['invites'] as List)
          .whereType<Map>()
          .map(_asMap)
          .toList(growable: false);
    } on DioException catch (error) {
      final payload = _asMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_INVITES_FETCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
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
    return _asInt(room['can_manage']) == 1 ||
        _asInt(room['can_manage_info']) == 1;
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

  static int _asInt(dynamic value, {int fallback = 0}) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? fallback;
  }
}
, caseSensitive: false).hasMatch(token.trim());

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
    return _asInt(room['can_manage']) == 1 ||
        _asInt(room['can_manage_info']) == 1;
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

  static int _asInt(dynamic value, {int fallback = 0}) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? fallback;
  }
}
