import 'dart:io';

import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Native adapter for the group/channel profile and access contract exposed by
/// ZenoraChat Web. UI widgets do not call legacy Telware room endpoints.
class ZenoraRoomProfileRepository {
  ZenoraRoomProfileRepository._();

  static final ZenoraRoomProfileRepository instance =
      ZenoraRoomProfileRepository._();

  final ZenoraApiClient _client = ZenoraApiClient.instance;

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

  /// Matches the Web distinction between editing room identity and delegated
  /// moderator rights. Only the room owner or site role "admin" has can_manage.
  static bool canManageRoom(Map<String, dynamic> room) {
    return _asInt(room['can_manage']) == 1;
  }

  /// Mirrors the current Web add-member policy:
  /// explicit invite permission can add to group/channel; ordinary active group
  /// members can add only while allow_member_add is enabled and they are not banned.
  static bool canAddMembers(Map<String, dynamic> room) {
    final permissions = _asMap(room['my_permissions']);
    final chatPermissions = _asMap(room['chat_permissions']);
    // The web policy treats only super users as membership-independent.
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
