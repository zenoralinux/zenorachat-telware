import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/user/model/zenora_security_models.dart';

class ZenoraSecurityRepository {
  ZenoraSecurityRepository({ZenoraApiClient? apiClient})
      : _api = apiClient ?? ZenoraApiClient.instance;

  static final ZenoraSecurityRepository instance = ZenoraSecurityRepository();

  final ZenoraApiClient _api;

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  List<dynamic> _list(dynamic value) =>
      value is List ? value : const <dynamic>[];

  bool _isCsrfInvalid(Response<dynamic>? response) {
    final payload = _map(response?.data);
    return response?.statusCode == 419 ||
        payload['error']?.toString() == 'CSRF_INVALID';
  }

  ZenoraApiException _apiError(
    Response<dynamic>? response, {
    String fallback = 'ZENORA_REQUEST_FAILED',
  }) {
    final payload = _map(response?.data);
    return ZenoraApiException(
      (payload['error'] ?? fallback).toString(),
      response?.statusCode,
    );
  }

  Future<Map<String, dynamic>> _get(String endpoint) async {
    try {
      final response = await _api.dio.get(
        endpoint,
        options: Options(headers: const {
          'Accept': 'application/json',
          'Cache-Control': 'no-cache',
          'X-Requested-With': 'XMLHttpRequest',
        }),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true) {
        throw _apiError(response, fallback: 'ZENORA_RESPONSE_INVALID');
      }
      return payload;
    } on DioException catch (error) {
      throw _apiError(error.response, fallback: 'ZENORA_NETWORK_ERROR');
    }
  }

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> fields,
  ) async {
    Future<Response<dynamic>> send(String token) => _api.dio.post(
      endpoint,
      data: FormData.fromMap(<String, dynamic>{...fields, 'csrf': token}),
      options: Options(
        headers: <String, String>{
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest',
          'X-CSRF-Token': token,
          'Cache-Control': 'no-store',
        },
        contentType: Headers.multipartFormDataContentType,
      ),
    );

    var token = await _api.getCsrfToken();
    late Response<dynamic> response;
    try {
      response = await send(token);
    } on DioException catch (error) {
      if (!_isCsrfInvalid(error.response)) {
        throw _apiError(error.response, fallback: 'ZENORA_NETWORK_ERROR');
      }
      token = await _api.getCsrfToken(forceRefresh: true);
      try {
        response = await send(token);
      } on DioException catch (retryError) {
        throw _apiError(retryError.response, fallback: 'ZENORA_RETRY_FAILED');
      }
    }

    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw _apiError(response, fallback: 'ZENORA_REQUEST_FAILED');
    }
    return payload;
  }

  Future<ZenoraSecurityUser> _hydrateUser(
    Map<String, dynamic> row, {
    String idField = 'id',
  }) async {
    final avatarPath = (row['avatar_path'] ?? '').toString().trim();
    Uint8List? avatarBytes;
    if (avatarPath.isNotEmpty) {
      try {
        avatarBytes = await _api.downloadAvatarBytes(avatarPath);
      } catch (_) {
        // An unavailable avatar must not hide a valid account row.
      }
    }
    return ZenoraSecurityUser.fromMap(
      row,
      idField: idField,
      avatarBytes: avatarBytes,
    );
  }

  Future<List<ZenoraSecurityUser>> fetchBlockedUsers() async {
    final payload = await _get('blocked_users_list.php');
    final users = await Future.wait(
      _list(payload['users']).map((item) => _hydrateUser(_map(item))),
    );
    return users.where((user) => user.id > 0).toList(growable: false);
  }

  /// Uses the account's Zenora contacts. Local phonebook entries cannot be
  /// linked safely because the public API does not expose phone numbers.
  Future<List<ZenoraSecurityUser>> fetchContacts() async {
    final payload = await _get('contacts_list.php');
    final users = await Future.wait(
      _list(payload['contacts']).map(
        (item) => _hydrateUser(_map(item), idField: 'user_id'),
      ),
    );
    return users.where((user) => user.id > 0).toList(growable: false);
  }

  Future<void> setUserBlocked({
    required int userId,
    required bool blocked,
  }) async {
    if (userId <= 0) throw const ZenoraApiException('INVALID_USER', 422);
    await _post('user_block_toggle.php', <String, dynamic>{
      'target_user_id': userId,
      'blocked': blocked ? 1 : 0,
    });
  }

  Future<List<ActiveSession>> fetchActiveSessions() async {
    final payload = await _get('active_sessions_list.php');
    return _list(payload['sessions'])
        .map((item) => ActiveSession.fromMap(_map(item)))
        .where((session) => session.id > 0)
        .toList(growable: false);
  }

  Future<bool> revokeSession(int sessionId) async {
    if (sessionId <= 0) {
      throw const ZenoraApiException('SESSION_ID_INVALID', 422);
    }
    final result = await _post('active_session_revoke.php', {
      'session_id': sessionId,
    });
    return result['current_revoked'] == true ||
        result['current_revoked'] == 1;
  }

  Future<int> revokeOtherSessions() async {
    final result = await _post(
      'active_sessions_revoke_others.php',
      const <String, dynamic>{},
    );
    return int.tryParse((result['revoked_count'] ?? '0').toString()) ?? 0;
  }

  Future<int> revokeAllSessions() async {
    final result = await _post(
      'active_sessions_revoke_all.php',
      const <String, dynamic>{},
    );
    return int.tryParse((result['revoked_count'] ?? '0').toString()) ?? 0;
  }
}
