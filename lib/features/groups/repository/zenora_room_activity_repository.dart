import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Read-only adapter for Zenora's existing Recent Actions / Admin Log API.
/// The Web API owns the 48-hour retention policy and room-admin authorization.
class ZenoraRoomActivityRepository {
  ZenoraRoomActivityRepository._();

  static final ZenoraRoomActivityRepository instance =
      ZenoraRoomActivityRepository._();

  final ZenoraApiClient _client = ZenoraApiClient.instance;

  static const Map<String, List<String>> eventCategories =
      <String, List<String>>{
    'members': <String>[
      'member.joined',
      'member.left',
      'member.removed',
      'member.banned',
      'member.unbanned',
      'member.muted',
      'member.unmuted',
    ],
    'administrators': <String>[
      'admin.added',
      'admin.removed',
      'admin.updated',
    ],
    'room_settings': <String>[
      'room.title_changed',
      'room.about_changed',
      'room.username_changed',
      'room.photo_changed',
      'room.permissions_changed',
    ],
    'messages': <String>[
      'message.edited',
      'message.deleted',
      'message.pinned',
      'message.unpinned',
    ],
  };

  static const Map<String, String> eventLabels = <String, String>{
    'member.joined': 'Member joined',
    'member.left': 'Member left',
    'member.removed': 'Member removed',
    'member.banned': 'Member banned',
    'member.unbanned': 'Member unbanned',
    'member.muted': 'Member muted',
    'member.unmuted': 'Member unmuted',
    'admin.added': 'Administrator added',
    'admin.removed': 'Administrator removed',
    'admin.updated': 'Administrator rights changed',
    'room.title_changed': 'Room name changed',
    'room.about_changed': 'Room description changed',
    'room.username_changed': 'Public username changed',
    'room.photo_changed': 'Room photo changed',
    'room.permissions_changed': 'Room permissions changed',
    'message.edited': 'Message edited',
    'message.deleted': 'Message deleted',
    'message.pinned': 'Message pinned',
    'message.unpinned': 'Message unpinned',
  };

  static List<String> get allEventTypes => eventCategories.values
      .expand((types) => types)
      .toList(growable: false);

  /// Matches room_activity_list.php and room_activity_filters.php:
  /// site admins bypass membership; delegated room admins must still be members.
  static bool canViewRecentActions(Map<String, dynamic> room) {
    final permissions = _asMap(room['my_permissions']);
    if (_asInt(permissions['is_super']) == 1) return true;
    return _asInt(permissions['is_room_admin']) == 1 &&
        _asInt(room['is_member']) == 1 &&
        _asInt(room['is_banned']) != 1;
  }

  /// null means every event type; an empty set is the API's explicit none.
  static String? encodeEventTypes(Set<String>? selected) {
    if (selected == null) return null;
    final allowed = allEventTypes.toSet();
    final normalized = selected.where(allowed.contains).toSet().toList()
      ..sort();
    if (normalized.isEmpty) return 'none';
    if (normalized.length == allowed.length) return null;
    return normalized.join(',');
  }

  /// null means every administrator; an empty set is the API's explicit none.
  static String? encodeActorIds(Set<int>? selected) {
    if (selected == null) return null;
    final ids = selected.where((id) => id > 0).toSet().toList()..sort();
    if (ids.isEmpty) return 'none';
    return ids.join(',');
  }

  Future<List<ZenoraRoomActivityActor>> fetchFilters({
    required int roomId,
  }) async {
    _validateRoomId(roomId);
    final response = await _get(
      'room_activity_filters.php',
      <String, dynamic>{'room_id': roomId},
      'ROOM_ACTIVITY_FILTERS_FAILED',
    );
    final rawActors = _listOfMaps(response['actors']);
    return rawActors
        .map(ZenoraRoomActivityActor.fromJson)
        .where((actor) => actor.id > 0)
        .toList(growable: false);
  }

  Future<ZenoraRoomActivityPage> fetchActivity({
    required int roomId,
    int? beforeId,
    int limit = 30,
    String query = '',
    Set<String>? eventTypes,
    Set<int>? actorIds,
  }) async {
    _validateRoomId(roomId);
    final boundedLimit = limit.clamp(1, 50);
    final params = <String, dynamic>{
      'room_id': roomId,
      'limit': boundedLimit,
      if (beforeId != null && beforeId > 0) 'before_id': beforeId,
      if (query.trim().isNotEmpty) 'q': query.trim(),
    };
    final encodedTypes = encodeEventTypes(eventTypes);
    final encodedActors = encodeActorIds(actorIds);
    if (encodedTypes != null) params['event_types'] = encodedTypes;
    if (encodedActors != null) params['actor_ids'] = encodedActors;

    final response = await _get(
      'room_activity_list.php',
      params,
      'ROOM_ACTIVITY_FETCH_FAILED',
    );
    _assertRoomId(response, roomId);
    return ZenoraRoomActivityPage.fromJson(response);
  }

  Future<Map<String, dynamic>> _get(
    String endpoint,
    Map<String, dynamic> query,
    String fallbackError,
  ) async {
    try {
      final response = await _client.dio.get(
        endpoint,
        queryParameters: query,
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asMap(response.data);
      if (payload['ok'] != true) {
        throw ZenoraApiException(
          (payload['error'] ?? fallbackError).toString(),
          response.statusCode ?? 502,
        );
      }
      return payload;
    } on DioException catch (error) {
      final payload = _asMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? fallbackError).toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  static void _validateRoomId(int roomId) {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
  }

  static void _assertRoomId(
    Map<String, dynamic> payload,
    int expectedRoomId,
  ) {
    final returned = _asInt(payload['room_id']);
    if (returned != expectedRoomId) {
      throw const ZenoraApiException('ROOM_ACTIVITY_ROOM_MISMATCH', 502);
    }
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  static List<Map<String, dynamic>> _listOfMaps(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.whereType<Map>().map(_asMap).toList(growable: false);
  }

  static int _asInt(dynamic value) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? 0;
  }

  static int? _nullableInt(dynamic value) {
    final parsed = int.tryParse((value ?? '').toString());
    return parsed == null || parsed <= 0 ? null : parsed;
  }

  static bool _asBool(dynamic value) =>
      value == true || value.toString() == '1';
}

class ZenoraRoomActivityActor {
  final int id;
  final String name;
  final String username;
  final String avatarPath;

  const ZenoraRoomActivityActor({
    required this.id,
    required this.name,
    required this.username,
    required this.avatarPath,
  });

  factory ZenoraRoomActivityActor.fromJson(Map<String, dynamic> json) {
    return ZenoraRoomActivityActor(
      id: ZenoraRoomActivityRepository._asInt(json['actor_user_id']),
      name: (json['actor_name'] ?? '').toString(),
      username: (json['actor_username'] ?? '').toString(),
      avatarPath: (json['actor_avatar_path'] ?? '').toString(),
    );
  }
}

class ZenoraRoomActivityPage {
  final int roomId;
  final List<ZenoraRoomActivityItem> items;
  final int? nextCursor;
  final bool hasMore;
  final int retentionHours;
  final int limit;

  const ZenoraRoomActivityPage({
    required this.roomId,
    required this.items,
    required this.nextCursor,
    required this.hasMore,
    required this.retentionHours,
    required this.limit,
  });

  factory ZenoraRoomActivityPage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((item) => ZenoraRoomActivityItem.fromJson(
                  item.map((key, value) => MapEntry(key.toString(), value)),
                ))
            .where((item) => item.id > 0)
            .toList(growable: false)
        : <ZenoraRoomActivityItem>[];
    return ZenoraRoomActivityPage(
      roomId: ZenoraRoomActivityRepository._asInt(json['room_id']),
      items: items,
      nextCursor: ZenoraRoomActivityRepository._nullableInt(
        json['next_cursor'],
      ),
      hasMore: ZenoraRoomActivityRepository._asBool(json['has_more']),
      retentionHours: ZenoraRoomActivityRepository._asInt(
        json['retention_hours'],
      ),
      limit: ZenoraRoomActivityRepository._asInt(json['limit']),
    );
  }
}

class ZenoraRoomActivityItem {
  final int id;
  final int roomId;
  final String eventType;
  final int actorUserId;
  final String actorName;
  final String actorUsername;
  final String actorAvatarPath;
  final int targetUserId;
  final String targetName;
  final String targetUsername;
  final String targetAvatarPath;
  final int messageId;
  final String summary;
  final Map<String, dynamic> eventData;
  final Map<String, dynamic> previousData;
  final Map<String, dynamic> newData;
  final Map<String, dynamic> messageSnapshot;
  final String createdAt;

  const ZenoraRoomActivityItem({
    required this.id,
    required this.roomId,
    required this.eventType,
    required this.actorUserId,
    required this.actorName,
    required this.actorUsername,
    required this.actorAvatarPath,
    required this.targetUserId,
    required this.targetName,
    required this.targetUsername,
    required this.targetAvatarPath,
    required this.messageId,
    required this.summary,
    required this.eventData,
    required this.previousData,
    required this.newData,
    required this.messageSnapshot,
    required this.createdAt,
  });

  factory ZenoraRoomActivityItem.fromJson(Map<String, dynamic> json) {
    return ZenoraRoomActivityItem(
      id: ZenoraRoomActivityRepository._asInt(json['id']),
      roomId: ZenoraRoomActivityRepository._asInt(json['room_id']),
      eventType: (json['event_type'] ?? '').toString(),
      actorUserId: ZenoraRoomActivityRepository._asInt(
        json['actor_user_id'],
      ),
      actorName: (json['actor_name'] ?? '').toString(),
      actorUsername: (json['actor_username'] ?? '').toString(),
      actorAvatarPath: (json['actor_avatar_path'] ?? '').toString(),
      targetUserId: ZenoraRoomActivityRepository._asInt(
        json['target_user_id'],
      ),
      targetName: (json['target_name'] ?? '').toString(),
      targetUsername: (json['target_username'] ?? '').toString(),
      targetAvatarPath: (json['target_avatar_path'] ?? '').toString(),
      messageId: ZenoraRoomActivityRepository._asInt(json['message_id']),
      summary: (json['summary'] ?? '').toString(),
      eventData: ZenoraRoomActivityRepository._asMap(json['event_data']),
      previousData: ZenoraRoomActivityRepository._asMap(
        json['previous_data'],
      ),
      newData: ZenoraRoomActivityRepository._asMap(json['new_data']),
      messageSnapshot: ZenoraRoomActivityRepository._asMap(
        json['message_snapshot'],
      ),
      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}
