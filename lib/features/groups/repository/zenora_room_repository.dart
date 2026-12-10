import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../../core/services/zenora_api_client.dart';

/// The only data-access layer for Zenora group and channel administration.
/// All requests use the same PHP cookie session and CSRF contract as chat.
class ZenoraRoomRepository {
  ZenoraRoomRepository._();

  static final ZenoraRoomRepository instance = ZenoraRoomRepository._();
  final ZenoraApiClient _api = ZenoraApiClient.instance;

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  String _string(dynamic value) => value == null ? '' : value.toString();

  Never _throwPayload(Map<String, dynamic> payload, int? statusCode, String fallback) {
    throw ZenoraApiException(
      _string(payload['error']).isNotEmpty ? _string(payload['error']) : fallback,
      statusCode ?? 502,
    );
  }

  Future<Map<String, dynamic>> _get(
    String endpoint, {
    Map<String, dynamic>? query,
  }) async {
    final response = await _api.dio.get(
      endpoint,
      queryParameters: query,
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      _throwPayload(payload, response.statusCode, 'ZENORA_REQUEST_FAILED');
    }
    return payload;
  }

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> fields, {
    File? avatar,
    String avatarField = 'avatar',
  }) async {
    final csrf = await _api.getCsrfToken();
    final data = <String, dynamic>{...fields};
    if (avatar != null) {
      if (!await avatar.exists() || await avatar.length() <= 0) {
        throw const ZenoraApiException('The selected image is empty.', 422);
      }
      data[avatarField] = await MultipartFile.fromFile(
        avatar.path,
        filename: avatar.uri.pathSegments.isEmpty
            ? 'room-avatar.jpg'
            : avatar.uri.pathSegments.last,
      );
    }
    final response = await _api.dio.post(
      endpoint,
      data: FormData.fromMap(data),
      options: Options(
        headers: <String, String>{'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      _throwPayload(payload, response.statusCode, 'ZENORA_UPDATE_FAILED');
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchRoomProfile(int roomId) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final payload = await _get(
      'room_profile_get.php',
      query: <String, dynamic>{'room_id': roomId},
    );
    final room = _map(payload['room']);
    if (room.isEmpty) {
      throw const ZenoraApiException('Room profile was not returned.', 502);
    }
    return room;
  }

  Future<Map<String, dynamic>> updateRoomProfile({
    required int roomId,
    required String name,
    required String chatId,
    required String bio,
    File? avatar,
  }) {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    return _post(
      'room_profile_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'name': name.trim(),
        'chat_id': chatId.trim().replaceFirst(RegExp(r'^@'), ''),
        'bio': bio.trim(),
      },
      avatar: avatar,
    );
  }

  Future<Map<String, dynamic>> updateRoomVisibility({
    required int roomId,
    required String visibility,
    String chatId = '',
  }) {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    return _post(
      'room_visibility_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'visibility': visibility.toLowerCase(),
        'chat_id': chatId.trim().replaceFirst(RegExp(r'^@'), ''),
      },
    );
  }

  Future<Map<String, dynamic>> fetchGroupPermissions(int roomId) {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    return _get(
      'room_chat_permissions_get.php',
      query: <String, dynamic>{'room_id': roomId},
    );
  }

  Future<Map<String, dynamic>> updateGroupPermissions({
    required int roomId,
    required Map<String, dynamic> permissions,
    List<String>? reactionEmojiAllowlist,
  }) {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final fields = <String, dynamic>{
      'room_id': roomId,
      for (final entry in permissions.entries)
        entry.key: entry.value == true || entry.value == 1 || entry.value == '1' ? 1 : 0,
      if (reactionEmojiAllowlist != null)
        'reaction_emoji_allowlist': jsonEncode(reactionEmojiAllowlist),
    };
    return _post('room_chat_permissions_update.php', fields);
  }

  Future<Map<String, dynamic>> fetchMembers({
    required int roomId,
    int limit = 80,
    int? beforeId,
    String? search,
    String filter = 'all',
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final query = <String, dynamic>{
      'room_id': roomId,
      'paged': 1,
      'limit': limit.clamp(10, 80),
      'filter': filter,
      if (beforeId != null && beforeId > 0) 'before_id': beforeId,
      if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
    };
    try {
      return await _get('room_members_list.php', query: query);
    } on DioException catch (error) {
      // Channel participant visibility is broader than channel admin-list
      // permission. Fall back only to the privacy-filtered participants API.
      if (error.response?.statusCode != 403) rethrow;
      final participants = await _api.fetchParticipants(roomId: roomId);
      return <String, dynamic>{
        'ok': true,
        'users': participants['users'] is List ? participants['users'] : <dynamic>[],
        'has_more': false,
        'next_cursor': null,
        'can_manage': false,
        'my_permissions': <String, dynamic>{},
      };
    }
  }

  Future<Map<String, dynamic>> addMembers({
    required int roomId,
    required List<int> userIds,
  }) {
    if (roomId <= 0 || userIds.isEmpty) {
      throw const ZenoraApiException('Choose at least one member.', 422);
    }
    return _post(
      'room_add_members.php',
      <String, dynamic>{
        'room_id': roomId,
        'user_ids': jsonEncode(userIds.where((id) => id > 0).toSet().toList()),
      },
    );
  }

  Future<Map<String, dynamic>> removeMember({
    required int roomId,
    required int userId,
  }) {
    if (roomId <= 0 || userId <= 0) {
      throw const ZenoraApiException('Invalid member identifier.', 422);
    }
    return _post(
      'room_member_remove.php',
      <String, dynamic>{'room_id': roomId, 'user_id': userId},
    );
  }

  Future<Map<String, dynamic>> addAdmin({
    required int roomId,
    required int userId,
    String title = '',
    Map<String, dynamic> permissions = const <String, dynamic>{},
  }) {
    if (roomId <= 0 || userId <= 0) {
      throw const ZenoraApiException('Invalid administrator identifier.', 422);
    }
    const keys = <String>[
      'can_ban',
      'can_mute',
      'can_delete_messages',
      'can_pin_messages',
      'can_post_messages',
      'can_edit_messages',
      'can_manage_admins',
      'can_invite_users',
    ];
    // The existing Telware menu exposes a single "Promote to admin" action,
    // not a granular rights editor. Grant the standard operational rights
    // while keeping the ability to appoint other admins owner-controlled.
    const standardPermissions = <String, dynamic>{
      'can_ban': true,
      'can_mute': true,
      'can_delete_messages': true,
      'can_pin_messages': true,
      'can_post_messages': true,
      'can_edit_messages': true,
      'can_manage_admins': false,
      'can_invite_users': true,
    };
    final effectivePermissions = permissions.isEmpty
        ? standardPermissions
        : permissions;
    return _post(
      'room_admins_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'user_id': userId,
        'action': 'add',
        'title': title,
        for (final key in keys)
          key: effectivePermissions[key] == true ||
                  effectivePermissions[key] == 1 ||
                  effectivePermissions[key] == '1'
              ? 1
              : 0,
      },
    );
  }

  Future<Map<String, dynamic>> updateAdmin({
    required int roomId,
    required int userId,
    required Map<String, dynamic> permissions,
    String title = '',
  }) {
    const keys = <String>[
      'can_ban',
      'can_mute',
      'can_delete_messages',
      'can_pin_messages',
      'can_post_messages',
      'can_edit_messages',
      'can_manage_admins',
      'can_invite_users',
    ];
    return _post(
      'room_admins_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'user_id': userId,
        'action': 'update',
        'title': title,
        for (final key in keys)
          key: permissions[key] == true || permissions[key] == 1 || permissions[key] == '1' ? 1 : 0,
      },
    );
  }

  Future<Map<String, dynamic>> removeAdmin({
    required int roomId,
    required int userId,
  }) {
    return _post(
      'room_admins_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'user_id': userId,
        'action': 'remove',
      },
    );
  }

  Future<Map<String, dynamic>> fetchInvites(int roomId) {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    return _get('room_invites.php', query: <String, dynamic>{'room_id': roomId});
  }

  Future<Map<String, dynamic>> createInvite({
    required int roomId,
    String label = '',
    int expiresInDays = 0,
    int usageLimit = 0,
    bool requiresApproval = false,
  }) {
    return _post(
      'room_invites.php',
      <String, dynamic>{
        'room_id': roomId,
        'action': 'create',
        'label': label,
        'expires_in_days': expiresInDays,
        'usage_limit': usageLimit,
        'requires_approval': requiresApproval ? 1 : 0,
      },
    );
  }

  Future<Map<String, dynamic>> createRoom({
    required String type,
    required String name,
    required String visibility,
    required List<int> memberIds,
    String chatId = '',
    String bio = '',
    File? avatar,
  }) {
    if (!const <String>{'group', 'channel'}.contains(type)) {
      throw const ZenoraApiException('Invalid room type.', 422);
    }
    return _post(
      'room_create.php',
      <String, dynamic>{
        'type': type,
        'name': name.trim(),
        'visibility': visibility.toLowerCase(),
        'chat_id': chatId.trim().replaceFirst(RegExp(r'^@'), ''),
        'bio': bio.trim(),
        'member_ids': jsonEncode(memberIds.where((id) => id > 0).toSet().toList()),
      },
      avatar: avatar,
    );
  }
}
