import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_local_media_variant_service.dart';

/// Profile and shared-content data access for the ZenoraChat PHP API.
///
/// This repository intentionally uses the same cookie/CSRF client as the
/// native chat bridge. It never sends Telware X-Session-Token headers.
class ZenoraProfileRepository {
  ZenoraProfileRepository._();

  static final ZenoraProfileRepository instance = ZenoraProfileRepository._();

  final ZenoraApiClient _api = ZenoraApiClient.instance;

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  List<dynamic> _list(dynamic value) =>
      value is List ? value : const <dynamic>[];

  String _string(dynamic value) => value == null ? '' : value.toString();

  int _int(dynamic value) => int.tryParse(_string(value)) ?? 0;

  bool _bool(dynamic value) =>
      value == true || value == 1 || value == '1' || value == 'true';

  /// Public profile handles are sourced from user_profiles.chat_id.
  static String publicUsernameOf(UserModel user) {
    return (user.publicUsername ?? '')
        .trim()
        .replaceFirst(RegExp(r'^@'), '');
  }

  /// Private usernames are shown only on the owner's profile or after a
  /// successful server-side privacy-filtered profile snapshot for another user.
  static String privateUsernameOf(
    UserModel user, {
    required bool isCurrentUser,
    required bool privacySnapshotLoaded,
  }) {
    if (user.isReservedSystemAccount) return '';
    if (!isCurrentUser && !privacySnapshotLoaded) return '';
    return user.username.trim().replaceFirst(RegExp(r'^@'), '');
  }

  String presenceLabel(Map<String, dynamic> row) {
    if (_bool(row['is_online'])) return 'online';
    final raw = _string(row['last_seen_at']).trim();
    final lastSeen = DateTime.tryParse(raw);
    if (lastSeen == null || raw.isEmpty) return 'last seen a long time ago';
    final age = DateTime.now().difference(lastSeen.toLocal());
    if (age.isNegative || age.inSeconds < 60) return 'last seen just now';
    if (age.inMinutes < 60) return 'last seen ' + age.inMinutes.toString() + ' minutes ago';
    if (age.inHours < 24) return 'last seen ' + age.inHours.toString() + ' hours ago';
    if (age.inDays < 7) return 'last seen ' + age.inDays.toString() + ' days ago';
    return 'last seen a long time ago';
  }

  Future<UserModel?> fetchUserProfile({
    required int userId,
    required bool isCurrentUser,
    int roomId = 0,
  }) async {
    if (userId <= 0) return null;

    Map<String, dynamic> row = <String, dynamic>{};
    var currentPresenceEnabled = true;
    if (isCurrentUser) {
      final rooms = await _api.fetchRooms();
      currentPresenceEnabled = _bool(rooms['presence_enabled']);
      row = _map(rooms['me']);
    } else {
      // The privacy snapshot is the authoritative profile contract for other
      // users. It returns private username, avatar and presence only when the
      // target user's live privacy policy allows this viewer to see them.
      final response = await _api.dio.get(
        'user_privacy_snapshot.php',
        queryParameters: <String, dynamic>{'user_id': userId},
        options: Options(headers: const {
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
        }),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true || payload['user'] is! Map) {
        throw ZenoraApiException(
          _string(payload['error']).isEmpty
              ? 'PROFILE_FETCH_FAILED'
              : _string(payload['error']),
          response.statusCode ?? 502,
        );
      }
      row = _map(payload['user']);
    }

    if (row.isEmpty) return null;
    final username = _string(row['username']).trim();
    final displayName = _string(
      row['display_name'] ?? row['screenFirstName'] ?? '',
    ).trim();
    // Do not fall back to the private login username when the server has
    // redacted it. A public display name or generic label is safer.
    // Never use the private login identifier as a profile-name fallback,
    // including on the owner's own profile.
    final resolvedName =
        displayName.isNotEmpty ? displayName : 'ZenoraChat user';
    final nameParts = resolvedName.isEmpty
        ? <String>[]
        : resolvedName.split(RegExp(r'\s+'));
    final firstName = nameParts.isEmpty ? '' : nameParts.first;
    final lastName = nameParts.length > 1 ? nameParts.skip(1).join(' ') : '';
    final avatarPath = _string(
      row['avatar_path'] ?? row['avatar_url'] ?? row['photo'],
    ).trim();
    final avatarUrl = avatarPath.isEmpty
        ? ''
        : (avatarPath.startsWith('http')
            ? avatarPath
            : _api.avatarThumbnailUrl(avatarPath));
    Uint8List? avatarBytes;
    if (avatarPath.isNotEmpty) {
      try {
        avatarBytes = await ZenoraLocalMediaVariantService.instance.loadAvatarBytes(
          avatarPath,
          edge: 160,
        );
      } catch (error) {
        debugPrint('[Zenora profile] protected avatar preload skipped: $error');
      }
    }

    final phone = _string(
      row['phone'] ?? row['phone_number'] ?? row['phoneNumber'],
    ).trim();

    return UserModel(
      id: userId.toString(),
      username: username,
      publicUsername: _string(row['chat_id']).trim(),
      screenFirstName: firstName,
      screenLastName: lastName,
      email: '',
      photo: avatarUrl.isEmpty ? null : avatarUrl,
      photoBytes: avatarBytes,
      status: isCurrentUser
          ? (currentPresenceEnabled ? 'online' : 'last seen a long time ago')
          : presenceLabel(row),
      bio: _string(row['bio']),
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: phone,
      isAdmin: _string(row['role']) == 'admin',
      accountStatus: _string(row['account_status']).isEmpty
          ? 'active'
          : _string(row['account_status']),
    );
  }

  /// Applies only the supplied profile fields. The Zenora PHP endpoint uses
  /// patch semantics so an edit cannot clear unrelated profile/media settings.
  Future<void> updateOwnProfile({
    String? displayName,
    String? bio,
    String? publicUsername,
  }) async {
    final fields = <String, dynamic>{};
    if (displayName != null) fields['display_name'] = displayName.trim();
    if (bio != null) fields['bio'] = bio.trim();
    if (publicUsername != null) fields['chat_id'] = publicUsername.trim();
    if (fields.isEmpty) return;

    final csrf = await _api.getCsrfToken();
    final response = await _api.dio.post(
      'profile_update.php',
      data: FormData.fromMap(fields),
      options: Options(
        headers: <String, String>{'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'PROFILE_UPDATE_FAILED'
            : _string(payload['error']),
        response.statusCode ?? 502,
      );
    }
  }

  /// Server-authoritative availability check for the public profile handle.
  Future<bool> isPublicUsernameAvailable(String username) async {
    final value = username.trim();
    if (value.isEmpty) return true;
    final response = await _api.dio.get(
      'profile_chat_id_check.php',
      queryParameters: <String, dynamic>{'chat_id': value},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'USERNAME_CHECK_FAILED'
            : _string(payload['error']),
        response.statusCode ?? 502,
      );
    }
    return _bool(payload['available']);
  }

  /// Reloads the authenticated profile from the same API contract used by
  /// Settings and persists no stale Telware account fields.
  Future<UserModel?> refreshCurrentUser(int userId) => fetchUserProfile(
        userId: userId,
        isCurrentUser: true,
      );

  Future<int> findPrivateRoomId(int otherUserId) async {
    if (otherUserId <= 0) return 0;
    final rooms = await _api.fetchRooms();
    for (final value in _list(rooms['dm_rooms'])) {
      final room = _map(value);
      if (_int(room['other_user_id']) == otherUserId) {
        return _int(room['id']);
      }
    }
    return 0;
  }

  Future<Map<String, dynamic>?> fetchPersonalChannel(int userId) async {
    if (userId <= 0) return null;
    try {
      final response = await _api.dio.get(
        'user_profile_channel.php',
        queryParameters: <String, dynamic>{'user_id': userId},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true) {
        throw ZenoraApiException(
          _string(payload['error']).isEmpty
              ? 'PERSONAL_CHANNEL_FETCH_FAILED'
              : _string(payload['error']),
          response.statusCode ?? 502,
        );
      }

      // PHP explicitly returns channel:null when no personal channel exists.
      // A missing or malformed field is an API contract failure, not absence.
      if (!payload.containsKey('channel')) {
        throw ZenoraApiException(
          'PERSONAL_CHANNEL_RESPONSE_INVALID',
          response.statusCode ?? 502,
        );
      }
      final rawChannel = payload['channel'];
      if (rawChannel == null) return null;
      if (rawChannel is! Map) {
        throw ZenoraApiException(
          'PERSONAL_CHANNEL_RESPONSE_INVALID',
          response.statusCode ?? 502,
        );
      }
      final channel = _map(rawChannel);
      if (channel.isEmpty || _int(channel['id']) <= 0) {
        throw ZenoraApiException(
          'PERSONAL_CHANNEL_RESPONSE_INVALID',
          response.statusCode ?? 502,
        );
      }
      return channel;
    } on DioException catch (error) {
      debugPrint(
        '[Zenora profile] personal channel API failed for user $userId '
        '(HTTP ${error.response?.statusCode ?? 'unknown'}): ${error.message}',
      );
      rethrow;
    }
  }

  /// Lists only public channels owned by the authenticated Zenora user.
  Future<List<Map<String, dynamic>>> fetchAvailablePersonalChannels() async {
    final response = await _api.dio.get(
      'profile_channels_available.php',
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'PERSONAL_CHANNELS_FETCH_FAILED'
            : _string(payload['error']),
        response.statusCode ?? 502,
      );
    }
    return _list(payload['channels'])
        .map(_map)
        .where((channel) => _int(channel['id']) > 0)
        .toList(growable: false);
  }

  /// Connects, changes or removes the personal channel using the same API
  /// contract as the Zenora web client. roomId=0 removes the connection.
  Future<void> updatePersonalChannel(int roomId) async {
    if (roomId < 0) {
      throw ArgumentError.value(roomId, 'roomId', 'Must be zero or positive.');
    }
    final csrf = await _api.getCsrfToken();
    final response = await _api.dio.post(
      'profile_channel_update.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId.toString(),
      }),
      options: Options(
        headers: <String, String>{'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'PERSONAL_CHANNEL_UPDATE_FAILED'
            : _string(payload['error']),
        response.statusCode ?? 502,
      );
    }
  }

  /// Resolves public upload paths returned by profile/channel APIs against
  /// the configured Zenora web root.
  String publicMediaUrl(dynamic rawUrl) => _api.resolvePublicUrl(_string(rawUrl));

  Future<List<Map<String, dynamic>>> fetchProfilePhotos(int userId) async {
    if (userId <= 0) return <Map<String, dynamic>>[];
    final response = await _api.dio.get(
      'profile_photos_list.php',
      queryParameters: <String, dynamic>{'user_id': userId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true || payload['hidden'] == true) {
      return <Map<String, dynamic>>[];
    }
    return _list(payload['photos'])
        .map(_map)
        .where((photo) => _string(photo['full_url']).isNotEmpty)
        .toList(growable: true);
  }

  Future<Uint8List?> downloadPhotoUrl(String rawUrl) async {
    final url = _api.resolvePublicUrl(rawUrl);
    if (url.isEmpty) return null;
    return _api.downloadProtectedBytes(url);
  }

  String protectedDownloadUrl(dynamic rawUrl) {
    final raw = _string(rawUrl).trim();
    if (raw.isEmpty) return '';
    final converted = _api.mediaDownloadUrlFromPublicUrl(raw);
    if (converted.isNotEmpty) return converted;
    return _api.resolvePublicUrl(raw);
  }

  Future<Map<String, dynamic>> fetchRoomMembersPage({
    required int roomId,
    Map<String, dynamic>? cursor,
    String? search,
    int limit = 40,
  }) async {
    if (roomId <= 0) {
      return <String, dynamic>{
        'items': <Map<String, dynamic>>[],
        'has_more': false,
        'next_cursor': null,
      };
    }

    // The paged member endpoint supports server-side search for groups and
    // users with channel member-list permission. Regular channel members are
    // still allowed to see the participant list, so fall back to participants
    // rather than weakening the endpoint's channel authorization rules.
    try {
      final query = <String, dynamic>{
        'room_id': roomId,
        'paged': 1,
        'limit': limit.clamp(10, 80),
        'filter': 'all',
        if (cursor != null && _int(cursor['before_id']) > 0)
          'before_id': _int(cursor['before_id']),
        if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
      };
      final response = await _api.dio.get(
        'room_members_list.php',
        queryParameters: query,
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _map(response.data);
      if (payload['ok'] == true && payload['users'] is List) {
        final nextId = _int(payload['next_cursor']);
        return <String, dynamic>{
          'items': _list(payload['users']).map(_map).toList(growable: false),
          'has_more': payload['has_more'] == true,
          'next_cursor': nextId > 0
              ? <String, dynamic>{'before_id': nextId}
              : null,
        };
      }
    } catch (error) {
      // Expected for channel members without can_invite_users/admin access.
      debugPrint('[Zenora profile] member-list endpoint unavailable; using participants: $error');
    }

    final payload = await _api.fetchParticipants(roomId: roomId);
    final needle = (search ?? '').trim().toLowerCase();
    final members = _list(payload['users'])
        .map(_map)
        .where((member) {
          if (needle.isEmpty) return true;
          final name = _string(member['display_name']).toLowerCase();
          final username = _string(member['username']).toLowerCase();
          return name.contains(needle) || username.contains(needle);
        })
        .toList(growable: false);
    return <String, dynamic>{
      'items': members,
      'has_more': false,
      'next_cursor': null,
    };
  }

  Future<Uint8List?> downloadMemberAvatar(Map<String, dynamic> member) {
    final avatarPath = _string(member['avatar_path']).trim();
    final avatar = avatarPath.isNotEmpty
        ? avatarPath
        : _string(member['avatar_url']).trim();
    if (avatar.isEmpty) return Future<Uint8List?>.value(null);
    return ZenoraLocalMediaVariantService.instance.loadAvatarBytes(
      avatar,
      edge: 128,
    );
  }

  Future<Map<String, dynamic>> fetchContentPage({
    required int roomId,
    required String type,
    Map<String, dynamic>? cursor,
    int limit = 30,
    String? search,
  }) async {
    if (type == 'groups') {
      throw const ZenoraApiException(
        'Common groups are loaded through the room membership API.',
        400,
      );
    }
    if (roomId <= 0) {
      return <String, dynamic>{
        'items': <Map<String, dynamic>>[],
        'has_more': false,
        'next_cursor': null,
      };
    }

    if (type == 'members') {
      return fetchRoomMembersPage(
        roomId: roomId,
        cursor: cursor,
        search: search,
        limit: limit,
      );
    }

    if (type == 'media') {
      final query = <String, dynamic>{
        'room_id': roomId,
        'limit': limit.clamp(10, 60),
        'direction': cursor == null ? 'around' : 'before',
        if (cursor != null) ...{
          'cursor_message_id': _int(cursor['message_id']),
          'cursor_sort_order': _int(cursor['sort_order']),
          'cursor_upload_id': _int(cursor['upload_id']),
        },
      };
      final response = await _api.dio.get(
        'media_timeline.php',
        queryParameters: query,
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true || payload['items'] is! List) {
        throw ZenoraApiException(
          _string(payload['error']).isEmpty
              ? 'PROFILE_MEDIA_FETCH_FAILED'
              : _string(payload['error']),
          response.statusCode ?? 502,
        );
      }
      final items = _list(payload['items']).map(_map).toList();
      final last = items.isEmpty ? <String, dynamic>{} : items.last;
      return <String, dynamic>{
        'items': items,
        'has_more': payload['has_before'] == true,
        'next_cursor': last.isEmpty
            ? null
            : <String, dynamic>{
                'message_id': _int(last['message_id']),
                'sort_order': _int(last['sort_order']),
                'upload_id': _int(last['upload_id']),
              },
      };
    }

    if (type == 'music') {
      // Use the dedicated music contract so ID3 tags and artwork are not lost
      // by the generic shared-file response.
      final query = <String, dynamic>{
        'room_id': roomId,
        'limit': limit.clamp(1, 100),
        if (cursor != null && _int(cursor['message_id']) > 0)
          'before_id': _int(cursor['message_id']),
      };
      final response = await _api.dio.get(
        'music_list.php',
        queryParameters: query,
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true || payload['tracks'] is! List) {
        throw ZenoraApiException(
          _string(payload['error']).isEmpty
              ? 'PROFILE_MUSIC_FETCH_FAILED'
              : _string(payload['error']),
          response.statusCode ?? 502,
        );
      }
      final tracks = _list(payload['tracks']).map((value) {
        final track = _map(value);
        final artwork = _string(track['artwork_url']).trim();
        final artworkThumbnail =
            _string(track['artwork_thumbnail_url']).trim();
        return <String, dynamic>{
          ...track,
          'original_name': _string(track['file_name']),
          'media_kind': 'music',
          'media_duration': track['duration'] ?? 0,
          'thumbnail_url':
              artworkThumbnail.isNotEmpty ? artworkThumbnail : artwork,
          'preview_url': artwork,
          'sort_order': 0,
          'upload_id': _int(track['upload_id']),
        };
      }).toList(growable: false);
      final pagination = _map(payload['pagination']);
      final nextId = _int(pagination['next_cursor']);
      return <String, dynamic>{
        'items': tracks,
        'has_more': pagination['has_more'] == true && nextId > 0,
        'next_cursor':
            nextId > 0 ? <String, dynamic>{'message_id': nextId} : null,
      };
    }

    const allowed = <String>{'files', 'voice', 'gifs'};
    if (!allowed.contains(type)) {
      throw const ZenoraApiException('Unsupported profile content tab.', 400);
    }
    final query = <String, dynamic>{
      'room_id': roomId,
      'type': type,
      'limit': limit.clamp(1, 50),
      if (cursor != null) ...{
        'cursor_message_id': _int(cursor['message_id']),
        'cursor_sort_order': _int(cursor['sort_order']),
        'cursor_upload_id': _int(cursor['upload_id']),
      },
    };
    final response = await _api.dio.get(
      'profile_shared_content.php',
      queryParameters: query,
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true || payload['items'] is! List) {
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'PROFILE_SHARED_CONTENT_FAILED'
            : _string(payload['error']),
        response.statusCode ?? 502,
      );
    }
    return <String, dynamic>{
      'items': _list(payload['items']).map(_map).toList(),
      'has_more': payload['has_more'] == true,
      'next_cursor': payload['next_cursor'],
    };
  }

  Future<List<Map<String, dynamic>>> fetchCommonGroups(int userId) async {
    if (userId <= 0) return <Map<String, dynamic>>[];
    final roomsPayload = await _api.fetchRooms();
    final candidates = _list(roomsPayload['rooms'])
        .map(_map)
        .where((room) =>
            _string(room['type']).toLowerCase() == 'group' &&
            _int(room['id']) > 0)
        .take(40)
        .toList(growable: false);
    final common = <Map<String, dynamic>>[];

    // Limit concurrent participant requests. The API authorizes each room
    // independently, so private groups the viewer cannot access never leak.
    for (var start = 0; start < candidates.length; start += 4) {
      final chunk = candidates.skip(start).take(4).toList();
      final checks = await Future.wait(chunk.map((room) async {
        try {
          final payload = await _api.fetchParticipants(roomId: _int(room['id']));
          final found = _list(payload['users']).any(
            (value) => _int(_map(value)['id']) == userId,
          );
          return found ? room : null;
        } catch (_) {
          return null;
        }
      }));
      for (final room in checks) {
        if (room != null) common.add(room);
      }
    }
    return common;
  }

  Future<String> downloadSharedMedia(
    Map<String, dynamic> item, {
    required int roomId,
  }) async {
    final url = protectedDownloadUrl(item['file_url']);
    if (url.isEmpty) {
      throw const ZenoraApiException('The media download URL is missing.', 404);
    }
    final messageId = _int(item['message_id']);
    final uploadId = _int(item['upload_id']);
    final fileName = _string(item['original_name']).trim().isEmpty
        ? 'shared-media'
        : _string(item['original_name']).trim();
    return _api.downloadProtectedMedia(
      url: url,
      fileName: fileName,
      cacheKey: 'profile_' + roomId.toString() + '_' +
          messageId.toString() + '_' + uploadId.toString(),
    );
  }

  Future<String> downloadSharedFile(
    Map<String, dynamic> item, {
    required int roomId,
  }) async {
    final url = protectedDownloadUrl(item['file_url']);
    if (url.isEmpty) {
      throw const ZenoraApiException('The file download URL is missing.', 404);
    }
    final messageId = _int(item['message_id']);
    final uploadId = _int(item['upload_id']);
    final fileName = _string(item['original_name']).trim().isEmpty
        ? 'shared-file'
        : _string(item['original_name']).trim();
    return _api.downloadProtectedMedia(
      url: url,
      fileName: fileName,
      cacheKey: 'profile_file_' + roomId.toString() + '_' +
          messageId.toString() + '_' + uploadId.toString(),
    );
  }

  final Map<String, Future<Uint8List?>> _thumbnailRequests =
      <String, Future<Uint8List?>>{};

  Future<Uint8List?> downloadItemThumbnail(Map<String, dynamic> item) async {
    // Do not download the original video/GIF just to paint a grid tile.
    // The backend emits a compact thumbnail URL for this purpose.
    final candidates = <dynamic>[
      item['thumbnail_url'],
      item['preview_url'],
    ];
    var raw = '';
    for (final candidate in candidates) {
      final value = _string(candidate).trim();
      if (value.isNotEmpty) {
        raw = value;
        break;
      }
    }
    if (raw.isEmpty) return null;
    final url = protectedDownloadUrl(raw);
    if (url.isEmpty) return null;

    final cached = _thumbnailRequests[url];
    if (cached != null) return cached;
    final pending = _api.downloadProtectedBytes(url);
    _thumbnailRequests[url] = pending;
    while (_thumbnailRequests.length > 256) {
      _thumbnailRequests.remove(_thumbnailRequests.keys.first);
    }
    try {
      final bytes = await pending;
      if (bytes == null) _thumbnailRequests.remove(url);
      return bytes;
    } catch (_) {
      _thumbnailRequests.remove(url);
      rethrow;
    }
  }

  Future<void> setProfilePhotoAsCurrent(int photoId) async {
    await _postPhotoAction('profile_photos_set_current.php', photoId);
  }

  Future<void> deleteProfilePhoto(int photoId) async {
    await _postPhotoAction('profile_photos_delete.php', photoId);
  }

  Future<void> _postPhotoAction(String endpoint, int photoId) async {
    if (photoId <= 0) {
      throw const ZenoraApiException('Invalid profile photo identifier.', 422);
    }
    final csrf = await _api.getCsrfToken();
    final response = await _api.dio.post(
      endpoint,
      data: FormData.fromMap(<String, dynamic>{'photo_id': photoId}),
      options: Options(
        headers: <String, String>{'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'PROFILE_PHOTO_UPDATE_FAILED'
            : _string(payload['error']),
        response.statusCode ?? 502,
      );
    }
    ZenoraApiClient.invalidateAvatarCache();
  }

  Future<List<Map<String, dynamic>>> uploadProfilePhoto(File file) async {
    if (!await file.exists() || await file.length() <= 0) {
      throw const ZenoraApiException('The selected photo is empty.', 422);
    }
    final csrf = await _api.getCsrfToken();
    final response = await _api.dio.post(
      'profile_photos_upload.php',
      data: FormData.fromMap(<String, dynamic>{
        'photo': await MultipartFile.fromFile(
          file.path,
          filename: file.uri.pathSegments.isEmpty
              ? 'profile-photo.jpg'
              : file.uri.pathSegments.last,
        ),
      }),
      options: Options(
        headers: <String, String>{'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'PROFILE_PHOTO_UPLOAD_FAILED'
            : _string(payload['error']),
        response.statusCode ?? 502,
      );
    }
    ZenoraApiClient.invalidateAvatarCache();
    return _list(payload['photos']).map(_map).toList();
  }
}
