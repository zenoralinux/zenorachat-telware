import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';

final zenoraProfileRepositoryProvider = Provider<ZenoraProfileRepository>(
  (ref) => ZenoraProfileRepository(ZenoraApiClient.instance),
);

/// The profile feature's only remote-data boundary. It deliberately talks to
/// Zenora's PHP API and never falls back to Telware's legacy REST endpoints.
class ZenoraProfileRepository {
  ZenoraProfileRepository(this._client);

  final ZenoraApiClient _client;

  Future<Map<String, dynamic>> fetchProfile({
    required String userId,
    String username = '',
    Map<String, dynamic>? fallback,
  }) async {
    try {
      return await _client.fetchUserProfile(
        userId: userId,
        username: username,
      );
    } on ZenoraApiException {
      if (fallback != null && (fallback['id'] ?? userId).toString() == userId) {
        return Map<String, dynamic>.from(fallback);
      }
      rethrow;
    }
  }

  Future<UserModel> toUserModel(Map<String, dynamic> profile) async {
    final id = (profile['id'] ?? '').toString();
    final username = (profile['username'] ?? '').toString();
    final displayName = (profile['display_name'] ?? username).toString().trim();
    final avatarPath = (profile['avatar_path'] ?? '').toString();
    final avatarUrl = _client.avatarThumbnailUrl(avatarPath);
    final isOnline = _asBool(profile['is_online']);
    final model = UserModel(
      id: id,
      username: username,
      screenFirstName: displayName.isEmpty ? username : displayName,
      screenLastName: '',
      email: '',
      photo: avatarUrl.isEmpty ? null : avatarUrl,
      status: isOnline
          ? 'online'
          : (profile['last_seen_at'] ?? profile['status'] ?? '').toString(),
      bio: (profile['bio'] ?? '').toString(),
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: (profile['phone_number'] ?? profile['phone'] ?? '').toString(),
      isAdmin: const {'admin', 'admin_viewer'}.contains(
        (profile['role'] ?? '').toString(),
      ),
    );
    if (avatarPath.isNotEmpty) {
      try {
        model.photoBytes = await _client.downloadAvatarBytes(avatarPath);
      } catch (_) {
        // Keep the authenticated thumbnail URL; a transient image failure
        // must not make the entire profile unavailable.
      }
    }
    return model;
  }

  Future<Map<String, dynamic>> fetchPersonalChannel(int userId) async {
    final result = await _client.fetchPersonalChannelProfile(userId: userId);
    final channel = result['channel'];
    return channel is Map
        ? Map<String, dynamic>.from(channel)
        : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> fetchPhotos({int? userId}) {
    return _client.fetchProfilePhotos(userId: userId);
  }

  Future<Map<String, dynamic>> uploadPhoto(File file) {
    return _client.uploadProfilePhoto(file);
  }

  Future<Map<String, dynamic>> setCurrentPhoto(int photoId) {
    return _client.setCurrentProfilePhoto(photoId);
  }

  Future<Map<String, dynamic>> deletePhoto(int photoId) {
    return _client.deleteProfilePhoto(photoId);
  }

  Future<Map<String, dynamic>> reorderPhotos(List<int> ids) {
    return _client.reorderProfilePhotos(ids);
  }

  Future<int> findPrivateRoomId({
    required String otherUserId,
    required List<ChatModel> localChats,
  }) async {
    final local = localChats.cast<ChatModel?>().firstWhere(
      (chat) =>
          chat != null &&
          chat.type == ChatType.private &&
          chat.userIds.contains(otherUserId),
      orElse: () => null,
    );
    final localId = int.tryParse(local?.id ?? '') ?? 0;
    if (localId > 0) return localId;

    final snapshot = await _client.fetchRooms();
    final rows = snapshot['dm_rooms'];
    if (rows is! List) return 0;
    for (final value in rows) {
      if (value is! Map) continue;
      final row = Map<String, dynamic>.from(value);
      if ((row['other_user_id'] ?? '').toString() == otherUserId) {
        return int.tryParse((row['id'] ?? '').toString()) ?? 0;
      }
    }
    return 0;
  }

  Future<List<Map<String, dynamic>>> fetchCommonGroups({
    required String otherUserId,
    required List<ChatModel> localChats,
  }) async {
    final snapshot = await _client.fetchRooms();
    final values = snapshot['rooms'];
    if (values is! List) return <Map<String, dynamic>>[];

    final candidates = values.whereType<Map>().map(
      (value) => Map<String, dynamic>.from(value),
    ).where((row) {
      final type = (row['type'] ?? '').toString().toLowerCase();
      return type == 'group' &&
          (int.tryParse((row['id'] ?? '').toString()) ?? 0) > 0;
    }).take(80).toList();

    final locallyConfirmed = localChats
        .where((chat) => chat.type == ChatType.group &&
            chat.userIds.contains(otherUserId))
        .map((chat) => chat.id ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();
    final results = <Map<String, dynamic>>[];
    // Keep requests bounded so opening a profile with many groups does not
    // cause an unbounded burst against the PHP API.
    for (var start = 0; start < candidates.length; start += 6) {
      final batch = candidates.skip(start).take(6);
      final checks = await Future.wait(batch.map((room) async {
        final roomId = int.tryParse((room['id'] ?? '').toString()) ?? 0;
        if (locallyConfirmed.contains(roomId.toString())) return room;
        try {
          final payload = await _client.fetchParticipants(roomId: roomId);
          final users = payload['users'];
          if (users is! List) return null;
          final shared = users.whereType<Map>().any(
            (user) => (user['id'] ?? '').toString() == otherUserId,
          );
          return shared ? room : null;
        } catch (_) {
          // A membership or privacy denial means this room is not a shared
          // group visible to the current account.
          return null;
        }
      }));
      results.addAll(checks.whereType<Map<String, dynamic>>());
    }
    results.sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
    return results;
  }

  Future<Map<String, dynamic>> fetchSharedPage({
    required int roomId,
    required String type,
    Map<String, dynamic>? cursor,
    int limit = 30,
  }) {
    return _client.fetchProfileSharedContent(
      roomId: roomId,
      type: type,
      cursor: cursor,
      limit: limit,
    );
  }

  Future<Map<String, dynamic>> fetchMediaPage({
    required int roomId,
    Map<String, dynamic>? cursor,
    int limit = 40,
  }) {
    return _client.fetchProfileMediaTimeline(
      roomId: roomId,
      cursor: cursor,
      limit: limit,
    );
  }

  String secureMediaUrl(dynamic publicUrl) {
    return _client.mediaDownloadUrlFromPublicUrl(publicUrl);
  }

  Future<Uint8List?> downloadPreview(dynamic publicUrl) async {
    final raw = (publicUrl ?? '').toString().trim();
    if (raw.isEmpty) return null;
    if (raw.contains('avatar_thumbnail.php')) {
      return _client.downloadAvatarBytes(raw);
    }
    final secureUrl = secureMediaUrl(raw);
    if (secureUrl.isEmpty) return null;
    return _client.downloadProtectedBytes(secureUrl);
  }

  bool _asBool(dynamic value) {
    if (value == true || value == 1) return true;
    final normalized = (value ?? '').toString().trim().toLowerCase();
    return normalized == '1' || normalized == 'true' || normalized == 'yes';
  }
}
