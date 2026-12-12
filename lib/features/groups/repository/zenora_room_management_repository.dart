import 'dart:io';

import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Native adapter for the room-management contract already used by ZenoraChat Web.
///
/// It deliberately owns only room profile, visibility/username and invite-link
/// operations. Other Telware group features continue using their existing flows.
class ZenoraRoomManagementRepository {
  ZenoraRoomManagementRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

  final ZenoraApiClient _client;

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  ZenoraApiException _translateDioError(DioException error) {
    final payload = _asMap(error.response?.data);
    final message = (payload['error'] ?? error.message ?? 'NETWORK_ERROR').toString();
    return ZenoraApiException(message, error.response?.statusCode);
  }

  Map<String, dynamic> _requireOk(
    dynamic raw, {
    int? statusCode,
    String fallback = 'REQUEST_FAILED',
  }) {
    final payload = _asMap(raw);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? fallback).toString(),
        statusCode,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchRoomProfile(int roomId) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    try {
      final response = await _client.dio.get(
        'room_profile_get.php',
        queryParameters: <String, dynamic>{'room_id': roomId},
      );
      final payload = _requireOk(
        response.data,
        statusCode: response.statusCode,
        fallback: 'ROOM_PROFILE_GET_FAILED',
      );
      final room = _asMap(payload['room']);
      if (room.isEmpty) {
        throw ZenoraApiException(
          'ROOM_PROFILE_MISSING',
          response.statusCode ?? 502,
        );
      }
      return room;
    } on DioException catch (error) {
      throw _translateDioError(error);
    }
  }

  Future<Map<String, dynamic>> _postForm(
    String endpoint,
    Map<String, String> values, {
    File? avatar,
  }) async {
    Future<Response<dynamic>> send(String csrf) async {
      final fields = <String, dynamic>{
        ...values,
        'csrf': csrf,
      };
      if (avatar != null && await avatar.exists()) {
        fields['avatar'] = await MultipartFile.fromFile(
          avatar.path,
          filename: avatar.uri.pathSegments.isEmpty
              ? 'room-avatar.jpg'
              : avatar.uri.pathSegments.last,
        );
      }
      return _client.dio.post(
        endpoint,
        data: FormData.fromMap(fields),
        options: Options(
          headers: <String, String>{'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        ),
      );
    }

    var csrf = await _client.getCsrfToken();
    Response<dynamic> response;
    try {
      response = await send(csrf);
    } on DioException catch (error) {
      if (error.response?.statusCode != 419) {
        throw _translateDioError(error);
      }
      csrf = await _client.getCsrfToken(forceRefresh: true);
      try {
        response = await send(csrf);
      } on DioException catch (retryError) {
        throw _translateDioError(retryError);
      }
    }

    final payload = _requireOk(
      response.data,
      statusCode: response.statusCode,
      fallback: 'ROOM_MANAGEMENT_UPDATE_FAILED',
    );
    return payload;
  }

  /// Update the complete editable room profile in one server transaction:
  /// title, about text, avatar, visibility and the public username.
  Future<Map<String, dynamic>> updateRoomProfile({
    required int roomId,
    required String name,
    required String bio,
    required String chatId,
    required String visibility,
    File? avatar,
    bool removeAvatar = false,
  }) async {
    final normalizedVisibility = visibility.trim().toLowerCase();
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    if (!const <String>{'public', 'private'}.contains(normalizedVisibility)) {
      throw const ZenoraApiException('VISIBILITY_INVALID', 422);
    }
    if (avatar != null && removeAvatar) {
      throw const ZenoraApiException('AVATAR_ACTION_CONFLICT', 422);
    }
    final normalizedChatId = normalizedVisibility == 'public'
        ? chatId.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase()
        : '';
    final result = await _postForm(
      'room_profile_update.php',
      <String, String>{
        'room_id': roomId.toString(),
        'name': name.trim(),
        'bio': bio.trim(),
        'chat_id': normalizedChatId,
        'visibility': normalizedVisibility,
        'remove_avatar': removeAvatar ? '1' : '0',
      },
      avatar: avatar,
    );
    ZenoraApiClient.invalidateAvatarCache();
    return result;
  }

  /// Change public/private visibility and the public username atomically on Web.
  Future<Map<String, dynamic>> updateRoomVisibility({
    required int roomId,
    required String visibility,
    required String chatId,
  }) async {
    final normalizedVisibility = visibility.trim().toLowerCase();
    if (roomId <= 0 ||
        !const <String>{'public', 'private'}.contains(normalizedVisibility)) {
      throw const ZenoraApiException('VISIBILITY_INVALID', 422);
    }
    return _postForm(
      'room_visibility_update.php',
      <String, String>{
        'room_id': roomId.toString(),
        'visibility': normalizedVisibility,
        'chat_id': normalizedVisibility == 'public'
            ? chatId.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase()
            : '',
      },
    );
  }

  Future<Map<String, dynamic>> checkPublicUsername({
    required int roomId,
    required String username,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    try {
      final response = await _client.dio.get(
        'room_username_check.php',
        queryParameters: <String, dynamic>{
          'room_id': roomId,
          'username': username.trim().replaceFirst(RegExp(r'^@'), ''),
        },
      );
      return _requireOk(
        response.data,
        statusCode: response.statusCode,
        fallback: 'USERNAME_CHECK_UNAVAILABLE',
      );
    } on DioException catch (error) {
      throw _translateDioError(error);
    }
  }

  Future<List<Map<String, dynamic>>> fetchInviteLinks(int roomId) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    try {
      final response = await _client.dio.get(
        'room_invites.php',
        queryParameters: <String, dynamic>{'room_id': roomId},
      );
      final payload = _requireOk(
        response.data,
        statusCode: response.statusCode,
        fallback: 'ROOM_INVITES_FETCH_FAILED',
      );
      final rawInvites = payload['invites'];
      if (rawInvites is! List) return <Map<String, dynamic>>[];
      return rawInvites.map(_asMap).toList(growable: false);
    } on DioException catch (error) {
      throw _translateDioError(error);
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
        expiresInDays < 0 ||
        !const <int>{0, 1, 7, 30, 365}.contains(expiresInDays) ||
        usageLimit < 0 ||
        usageLimit > 100000) {
      throw const ZenoraApiException('INVITE_OPTIONS_INVALID', 422);
    }
    return _postForm(
      'room_invites.php',
      <String, String>{
        'action': 'create',
        'room_id': roomId.toString(),
        'label': label.trim(),
        'expires_in_days': expiresInDays.toString(),
        'usage_limit': usageLimit.toString(),
        'requires_approval': requiresApproval ? '1' : '0',
      },
    );
  }

  Future<void> revokeInviteLink({
    required int roomId,
    required int inviteId,
  }) async {
    if (roomId <= 0 || inviteId <= 0) {
      throw const ZenoraApiException('INVITE_ID_REQUIRED', 422);
    }
    await _postForm(
      'room_invites.php',
      <String, String>{
        'action': 'revoke',
        'room_id': roomId.toString(),
        'invite_id': inviteId.toString(),
      },
    );
  }

  String buildInviteUrl(String token) {
    final normalized = token.trim();
    if (normalized.isEmpty) return '';
    return Uri.parse(_client.webBaseUrl)
        .replace(queryParameters: <String, String>{'joinchat': normalized})
        .toString();
  }
}
