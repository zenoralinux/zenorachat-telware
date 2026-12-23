import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Lightweight server-authoritative counters for Privacy and Security.
class ZenoraPrivacySecuritySummary {
  const ZenoraPrivacySecuritySummary({
    required this.blockedUsersCount,
    required this.activeSessionsEnabled,
    required this.activeSessionsCount,
  });

  final int blockedUsersCount;
  final bool activeSessionsEnabled;
  final int? activeSessionsCount;

  factory ZenoraPrivacySecuritySummary.fromMap(Map<String, dynamic> map) {
    final enabled = _asBool(map['active_sessions_enabled']);
    final rawSessionsCount = map['active_sessions_count'];
    return ZenoraPrivacySecuritySummary(
      blockedUsersCount: _asInt(map['blocked_users_count']),
      activeSessionsEnabled: enabled,
      activeSessionsCount: enabled
          ? int.tryParse(rawSessionsCount?.toString() ?? '')
          : null,
    );
  }
}

/// A server-authoritative ZenoraChat login session.
class ZenoraActiveSession {
  const ZenoraActiveSession({
    required this.id,
    required this.isCurrent,
    required this.deviceName,
    required this.browser,
    required this.platform,
    required this.ipAddress,
    required this.createdAt,
    required this.lastActiveAt,
  });

  final int id;
  final bool isCurrent;
  final String deviceName;
  final String browser;
  final String platform;
  final String ipAddress;
  final String createdAt;
  final String lastActiveAt;

  factory ZenoraActiveSession.fromMap(Map<String, dynamic> map) {
    return ZenoraActiveSession(
      id: _asInt(map['id']),
      isCurrent: _asBool(map['is_current']),
      deviceName: _asString(map['device_name']),
      browser: _asString(map['browser']),
      platform: _asString(map['platform']),
      ipAddress: _asString(map['ip_address']),
      createdAt: _asString(map['created_at']),
      lastActiveAt: _asString(map['last_active_at']),
    );
  }
}

class ZenoraSecurityRepository {
  ZenoraSecurityRepository({ZenoraApiClient? api}) : _apiOverride = api;

  // Resolve the singleton only when a real request is made. This keeps fake
  // repositories and pure view-model tests independent of dotenv/Hive setup.
  final ZenoraApiClient? _apiOverride;
  ZenoraApiClient get _api => _apiOverride ?? ZenoraApiClient.instance;

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  String _string(dynamic value) => value == null ? '' : value.toString();

  Future<Map<String, dynamic>> _getJson(String path) async {
    try {
      final response = await _api.dio.get(
        path,
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true) {
        throw ZenoraApiException(
          _string(payload['error']).isEmpty
              ? 'ZENORA_SECURITY_REQUEST_FAILED'
              : _string(payload['error']),
          response.statusCode ?? 502,
        );
      }
      return payload;
    } on DioException catch (error) {
      final payload = _map(error.response?.data);
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'ZENORA_SECURITY_REQUEST_FAILED'
            : _string(payload['error']),
        error.response?.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>> _postForm(
    String path,
    Map<String, dynamic> fields,
  ) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final csrf = await _api.getCsrfToken(forceRefresh: attempt > 0);
      try {
        final response = await _api.dio.post(
          path,
          data: FormData.fromMap(fields),
          options: Options(
            headers: {'X-CSRF-Token': csrf},
            contentType: Headers.multipartFormDataContentType,
          ),
        );
        final payload = _map(response.data);
        if (payload['ok'] == true) return payload;

        final errorCode = _string(payload['error']);
        if (attempt == 0 && errorCode == 'CSRF_INVALID') continue;
        throw ZenoraApiException(
          errorCode.isEmpty ? 'ZENORA_SECURITY_REQUEST_FAILED' : errorCode,
          response.statusCode ?? 502,
        );
      } on DioException catch (error) {
        final payload = _map(error.response?.data);
        final errorCode = _string(payload['error']);
        final statusCode = error.response?.statusCode;
        if (attempt == 0 && (statusCode == 419 || errorCode == 'CSRF_INVALID')) {
          continue;
        }
        throw ZenoraApiException(
          errorCode.isEmpty ? 'ZENORA_SECURITY_REQUEST_FAILED' : errorCode,
          statusCode,
        );
      }
    }
    throw const ZenoraApiException('CSRF_TOKEN_UNAVAILABLE', 419);
  }

  Future<UserModel> _userFromMap(
    Map<String, dynamic> row, {
    String preferredDisplayName = '',
  }) async {
    final username = _string(row['username']).trim();
    final displayName = preferredDisplayName.trim().isNotEmpty
        ? preferredDisplayName.trim()
        : _string(row['display_name']).trim();
    final resolvedName = displayName.isNotEmpty
        ? displayName
        : (username.isNotEmpty ? username : 'ZenoraChat user');
    final nameParts = resolvedName.split(RegExp(r'\s+'));
    final avatarPath = _string(
      row['avatar_path'] ?? row['avatar_url'],
    ).trim();

    Uint8List? photoBytes;
    if (avatarPath.isNotEmpty) {
      try {
        photoBytes = await _api.downloadAvatarBytes(avatarPath);
      } catch (error) {
        // Profile data remains usable if an optional avatar download fails.
        debugPrint('[Zenora security] avatar preload skipped: $error');
      }
    }

    return UserModel(
      username: username,
      screenFirstName: nameParts.isEmpty ? resolvedName : nameParts.first,
      screenLastName:
          nameParts.length > 1 ? nameParts.skip(1).join(' ') : '',
      email: '',
      photo: avatarPath.isEmpty ? null : _api.avatarThumbnailUrl(avatarPath),
      photoBytes: photoBytes,
      status: _asBool(row['is_online']) ? 'online' : '',
      bio: _string(row['bio']),
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: '',
      id: _string(row['id'] ?? row['user_id']),
      publicUsername: _string(row['chat_id']),
      isAdmin: _string(row['role']) == 'admin' ||
          _string(row['role']) == 'admin_viewer',
      accountStatus: 'active',
    );
  }

  /// Reads low-cost counters without loading full blocked-user profiles or
  /// downloading any avatars.
  Future<ZenoraPrivacySecuritySummary> fetchPrivacySecuritySummary() async {
    final payload = await _getJson('privacy_security_summary.php');
    return ZenoraPrivacySecuritySummary.fromMap(payload);
  }

  /// Reads the administrator-controlled account deletion setting from
  /// the canonical rooms snapshot. The server remains authoritative at submit time.
  Future<bool> fetchAccountDeletionEnabled() async {
    final payload = await _api.fetchRooms();
    return _asBool(payload['allow_user_account_deletion']);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    await _postForm('password_change.php', {
      'current_password': currentPassword,
      'new_password': newPassword,
      'confirm_password': confirmPassword,
    });
  }

  /// account_delete.php revokes every server session and logs out itself.
  Future<void> deleteAccount({required String password}) async {
    await _postForm('account_delete.php', {'password': password});
  }

  /// Reads the same blocked-user source used by the ZenoraChat web client.
  Future<List<UserModel>> fetchBlockedUsers() async {
    final payload = await _getJson('blocked_users_list.php');
    final values = payload['users'];
    if (values is! List) {
      throw const ZenoraApiException('BLOCKED_USERS_RESPONSE_INVALID', 502);
    }

    final users = <UserModel>[];
    for (final value in values) {
      final row = _map(value);
      if (_asInt(row['id']) <= 0) continue;
      users.add(await _userFromMap(row));
    }
    return users;
  }

  /// Checks only the caller's own block list without loading or downloading
  /// every blocked user's profile photo.
  Future<bool> isUserBlocked(int userId) async {
    if (userId <= 0) {
      throw const ZenoraApiException('TARGET_REQUIRED', 422);
    }
    final payload = await _getJson('blocked_users_list.php');
    final values = payload['users'];
    if (values is! List) {
      throw const ZenoraApiException('BLOCKED_USERS_RESPONSE_INVALID', 502);
    }
    return values.any((value) {
      final row = _map(value);
      return int.tryParse(_string(row['id'])) == userId;
    });
  }

  /// Uses Zenora's saved contacts, not the phone's local address book.
  /// Every returned contact includes a real Zenora user identifier.
  Future<List<UserModel>> fetchContacts() async {
    final payload = await _getJson('contacts_list.php');
    final values = payload['contacts'];
    if (values is! List) {
      throw const ZenoraApiException('CONTACTS_RESPONSE_INVALID', 502);
    }

    final contacts = <UserModel>[];
    for (final value in values) {
      final row = _map(value);
      if (_asInt(row['user_id']) <= 0) continue;
      contacts.add(await _userFromMap(
        row,
        preferredDisplayName: _string(row['custom_name']),
      ));
    }
    return contacts;
  }

  Future<void> setUserBlocked({
    required int userId,
    required bool blocked,
  }) async {
    if (userId <= 0) {
      throw const ZenoraApiException('TARGET_REQUIRED', 422);
    }
    await _postForm('user_block_toggle.php', {
      'target_user_id': userId,
      'blocked': blocked ? 1 : 0,
    });
  }

  Future<List<ZenoraActiveSession>> fetchActiveSessions() async {
    final payload = await _getJson('active_sessions_list.php');
    final values = payload['sessions'];
    if (values is! List) {
      throw const ZenoraApiException('ACTIVE_SESSIONS_RESPONSE_INVALID', 502);
    }
    return values
        .whereType<Map>()
        .map((value) => ZenoraActiveSession.fromMap(_map(value)))
        .where((session) => session.id > 0)
        .toList(growable: false);
  }

  Future<void> revokeSession(int sessionId) async {
    if (sessionId <= 0) {
      throw const ZenoraApiException('SESSION_ID_INVALID', 422);
    }
    await _postForm('active_session_revoke.php', {
      'session_id': sessionId,
    });
  }

  Future<void> revokeOtherSessions() async {
    await _postForm('active_sessions_revoke_others.php', <String, dynamic>{});
  }

  Future<void> revokeCurrentSession() async {
    final sessions = await fetchActiveSessions();
    ZenoraActiveSession? current;
    for (final session in sessions) {
      if (session.isCurrent) {
        current = session;
        break;
      }
    }
    if (current == null) {
      throw const ZenoraApiException('CURRENT_SESSION_NOT_FOUND', 401);
    }
    final result = await _postForm('active_session_revoke.php', {
      'session_id': current.id,
    });
    if (!_asBool(result['current_revoked'])) {
      throw const ZenoraApiException('CURRENT_SESSION_REVOKE_FAILED', 502);
    }
  }

  /// Revokes all other sessions first, then revokes the current server session.
  /// The caller clears the local identity only after both requests succeed.
  Future<void> revokeAllSessions() async {
    await revokeOtherSessions();
    await revokeCurrentSession();
  }
}

int _asInt(dynamic value) => int.tryParse(value?.toString() ?? '') ?? 0;

bool _asBool(dynamic value) =>
    value == true || value == 1 || value == '1' || value == 'true';

String _asString(dynamic value) => value == null ? '' : value.toString();
