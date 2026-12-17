import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Server-backed member and administrator operations for Zenora groups/channels.
/// The PHP endpoints remain authoritative for membership and delegated rights.
class ZenoraRoomMembersRepository {
  ZenoraRoomMembersRepository._();

  static final ZenoraRoomMembersRepository instance =
      ZenoraRoomMembersRepository._();

  final ZenoraApiClient _client = ZenoraApiClient.instance;

  static final Map<int, _AdminTitleCacheEntry> _adminTitleCache =
      <int, _AdminTitleCacheEntry>{};
  static final Map<int, Future<Map<int, String>>> _adminTitleRequests =
      <int, Future<Map<int, String>>>{};

  /// Loads custom administrator titles from the ordinary member-list endpoint.
  /// Concurrent message bubbles in the same room share one request and the
  /// snapshot is reused briefly instead of polling once per message.
  Future<Map<int, String>> fetchAdminTitles({required int roomId}) async {
    _validateRoomId(roomId);
    final now = DateTime.now();
    final cached = _adminTitleCache[roomId];
    if (cached != null &&
        now.difference(cached.fetchedAt) < const Duration(seconds: 45)) {
      return cached.titles;
    }

    final pending = _adminTitleRequests[roomId];
    if (pending != null) return pending;

    final request = _loadAdminTitles(roomId);
    _adminTitleRequests[roomId] = request;
    try {
      final titles = await request;
      _adminTitleCache[roomId] = _AdminTitleCacheEntry(
        fetchedAt: DateTime.now(),
        titles: titles,
      );
      return titles;
    } finally {
      if (identical(_adminTitleRequests[roomId], request)) {
        _adminTitleRequests.remove(roomId);
      }
    }
  }

  /// Call after a room-admin title or role is changed.
  void invalidateAdminTitles(int roomId) {
    _adminTitleCache.remove(roomId);
    _adminTitleRequests.remove(roomId);
  }

  Future<Map<int, String>> _loadAdminTitles(int roomId) async {
    final titles = <int, String>{};
    int? beforeId;
    for (var pageIndex = 0; pageIndex < 20; pageIndex++) {
      final page = await fetchMembers(
        roomId: roomId,
        filter: 'admins',
        beforeId: beforeId,
        limit: 80,
      );
      for (final member in page.users) {
        final userId = _asInt(member['id']);
        final title = (member['admin_title'] ?? '').toString().trim();
        if (userId > 0 && title.isNotEmpty) {
          titles[userId] = title;
        }
      }
      final nextCursor = page.nextCursor;
      if (!page.hasMore ||
          nextCursor == null ||
          nextCursor == beforeId ||
          page.users.isEmpty) {
        break;
      }
      beforeId = nextCursor;
    }
    return Map<int, String>.unmodifiable(titles);
  }

  Future<ZenoraRoomMemberPage> fetchMembers({
    required int roomId,
    String filter = 'all',
    String query = '',
    int? beforeId,
    int limit = 40,
  }) async {
    _validateRoomId(roomId);
    final normalizedFilter = normalizeMemberFilter(filter);
    if (normalizedFilter == 'banned') {
      final users = await fetchBannedMembers(roomId: roomId);
      return ZenoraRoomMemberPage(
        roomId: roomId,
        users: users,
        total: users.length,
        totalMembers: users.length,
        hasMore: false,
        nextCursor: null,
        canManage: false,
        canModerate: true,
        canViewMuted: false,
        myPermissions: const <String, dynamic>{},
      );
    }

    final response = await _get(
      'room_members_list.php',
      <String, dynamic>{
        'room_id': roomId,
        'paged': 1,
        'limit': _boundedLimit(limit, maximum: 80),
        'filter': normalizedFilter,
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (beforeId != null && beforeId > 0) 'before_id': beforeId,
      },
      'ROOM_MEMBERS_FETCH_FAILED',
    );
    _assertRoomId(response, roomId);
    return ZenoraRoomMemberPage.fromJson(response);
  }

  Future<List<Map<String, dynamic>>> fetchBannedMembers({
    required int roomId,
  }) async {
    _validateRoomId(roomId);
    final response = await _get(
      'room_banned_list.php',
      <String, dynamic>{'room_id': roomId},
      'ROOM_BANNED_MEMBERS_FETCH_FAILED',
    );
    _assertRoomId(response, roomId);
    return _listOfMaps(response['users']);
  }

  Future<ZenoraRoomAdminPage> fetchAdmins({
    required int roomId,
    required String view,
    String query = '',
    int? beforeId,
    int limit = 40,
  }) async {
    _validateRoomId(roomId);
    final normalizedView = const <String>{'admins', 'candidates'}.contains(view)
        ? view
        : 'admins';
    final response = await _get(
      'room_admins_list.php',
      <String, dynamic>{
        'room_id': roomId,
        'view': normalizedView,
        'paged': 1,
        'limit': _boundedLimit(limit, maximum: 80),
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (beforeId != null && beforeId > 0) 'before_id': beforeId,
      },
      'ROOM_ADMINS_FETCH_FAILED',
    );
    _assertRoomId(response, roomId);
    return ZenoraRoomAdminPage.fromJson(response);
  }

  Future<ZenoraRoomMemberPage> searchAddableMembers({
    required int roomId,
    String scope = 'contacts',
    String query = '',
    int? beforeId,
    int limit = 40,
  }) async {
    _validateRoomId(roomId);
    final normalizedScope = scope == 'all' ? 'all' : 'contacts';
    final response = await _get(
      'room_add_members_search.php',
      <String, dynamic>{
        'room_id': roomId,
        'scope': normalizedScope,
        'limit': _boundedLimit(limit, maximum: 50),
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (beforeId != null && beforeId > 0) 'before_id': beforeId,
      },
      'ROOM_ADD_MEMBERS_SEARCH_FAILED',
    );
    // The Web API intentionally returns {requires_query:true} without
    // room_id when the all-users scope is opened before the minimum query.
    if (!_asBool(response['requires_query'])) {
      _assertRoomId(response, roomId);
    }
    return ZenoraRoomMemberPage(
      roomId: roomId,
      users: _listOfMaps(response['users']),
      total: _asInt(response['total']),
      totalMembers: 0,
      hasMore: _asBool(response['has_more']),
      nextCursor: _nullableInt(response['next_cursor']),
      canManage: false,
      canModerate: false,
      canViewMuted: false,
      myPermissions: const <String, dynamic>{},
      requiresQuery: _asBool(response['requires_query']),
      maxSelection: _asInt(response['max_selection'], fallback: 50),
    );
  }

  Future<Map<String, dynamic>> addMembers({
    required int roomId,
    required List<int> userIds,
  }) async {
    _validateRoomId(roomId);
    final ids = userIds.toSet().where((id) => id > 0).toList(growable: false);
    if (ids.isEmpty || ids.length > 50) {
      throw const ZenoraApiException('ROOM_ADD_MEMBERS_SELECTION_INVALID', 422);
    }
    final response = await _client.postRoomManagementForm(
      'room_add_members.php',
      <String, dynamic>{
        'room_id': roomId,
        'user_ids': jsonEncode(ids),
      },
    );
    _assertRoomId(response, roomId);
    final added = _asInt(response['added_count'], fallback: -1);
    if (added < 0 || response['added_user_ids'] is! List) {
      throw const ZenoraApiException('ROOM_ADD_MEMBERS_RESPONSE_INVALID', 502);
    }
    return response;
  }

  Future<Map<String, dynamic>> moderateMember({
    required int roomId,
    required int userId,
    required String action,
  }) async {
    _validateRoomId(roomId);
    if (userId <= 0 ||
        !const <String>{'ban', 'unban', 'mute', 'unmute'}.contains(action)) {
      throw const ZenoraApiException('ROOM_MEMBER_ACTION_INVALID', 422);
    }
    final response = await _client.postRoomManagementForm(
      'room_member_moderate.php',
      <String, dynamic>{
        'room_id': roomId,
        'user_id': userId,
        'action': action,
      },
    );
    _assertRoomId(response, roomId);
    if (_asInt(response['user_id']) != userId || response['state'] is! Map) {
      throw const ZenoraApiException('ROOM_MEMBER_ACTION_RESPONSE_INVALID', 502);
    }
    return response;
  }

  Future<Map<String, dynamic>> updateAdmin({
    required int roomId,
    required int userId,
    required String action,
    String title = '',
    required Map<String, int> permissions,
  }) async {
    _validateRoomId(roomId);
    if (userId <= 0 ||
        !const <String>{'add', 'update', 'remove'}.contains(action)) {
      throw const ZenoraApiException('ROOM_ADMIN_ACTION_INVALID', 422);
    }
    const supported = <String>{
      'can_manage_info',
      'can_ban',
      'can_mute',
      'can_delete_messages',
      'can_pin_messages',
      'can_post_messages',
      'can_edit_messages',
      'can_manage_admins',
      'can_invite_users',
    };
    final fields = <String, dynamic>{
      'room_id': roomId,
      'user_id': userId,
      'action': action,
    };
    if (action != 'remove') {
      fields['title'] = title.trim().substring(
            0,
            title.trim().length > 80 ? 80 : title.trim().length,
          );
      for (final entry in permissions.entries) {
        if (supported.contains(entry.key)) {
          fields[entry.key] = entry.value == 1 ? 1 : 0;
        }
      }
    }
    final response = await _client.postRoomManagementForm(
      'room_admins_update.php',
      fields,
    );
    if (response['ok'] != true) {
      throw const ZenoraApiException('ROOM_ADMIN_UPDATE_FAILED', 502);
    }
    invalidateAdminTitles(roomId);
    return response;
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

  static void _assertRoomId(Map<String, dynamic> payload, int expectedRoomId) {
    final returned = _asInt(payload['room_id']);
    if (returned != expectedRoomId) {
      throw const ZenoraApiException('ROOM_MANAGEMENT_ROOM_MISMATCH', 502);
    }
  }

  static int _boundedLimit(int value, {required int maximum}) {
    if (value < 10) return 10;
    if (value > maximum) return maximum;
    return value;
  }

  static String normalizeMemberFilter(String value) {
    const allowed = <String>{'all', 'admins', 'online', 'muted', 'banned'};
    return allowed.contains(value) ? value : 'all';
  }

  static bool canModerateMember({
    required Map<String, dynamic> permissions,
    required Map<String, dynamic> target,
    required bool actorIsSuper,
    required String roomType,
  }) {
    if (_asInt(target['is_owner']) == 1 ||
        _asInt(target['is_site_admin']) == 1) {
      return false;
    }
    if (_asInt(target['is_room_admin']) == 1 && !actorIsSuper) {
      return false;
    }
    final canBan = _asInt(permissions['can_ban']) == 1;
    final canMute = roomType == 'group' &&
        _asInt(permissions['can_mute']) == 1;
    return canBan || canMute;
  }

  /// Mirrors room_members_list.php access policy before exposing the UI route.
  static bool canViewMembers(Map<String, dynamic> room) {
    final permissions = _asMap(room['my_permissions']);
    final canManage = _asInt(room['can_manage']) == 1;
    final type = (room['type'] ?? '').toString();
    if (type == 'group') {
      return canManage || _asInt(room['is_member']) == 1;
    }
    if (type == 'channel') {
      return canManage ||
          _asInt(permissions['is_room_admin']) == 1 ||
          _asInt(permissions['can_invite_users']) == 1;
    }
    return false;
  }

  /// Only permissions returned inside room_admins_list.php's my_permissions
  /// snapshot can be delegated by a non-owner administrator.
  static bool canEditAdminPermission({
    required Map<String, dynamic> actorPermissions,
    required bool actorIsSuper,
    required String permission,
  }) {
    const supported = <String>{
      'can_manage_info',
      'can_ban',
      'can_mute',
      'can_delete_messages',
      'can_pin_messages',
      'can_post_messages',
      'can_edit_messages',
      'can_manage_admins',
      'can_invite_users',
    };
    if (!supported.contains(permission)) return false;
    return actorIsSuper || _asInt(actorPermissions[permission]) == 1;
  }

  static bool canManageAdminTarget(Map<String, dynamic> target) {
    return _asInt(target['is_owner']) != 1 &&
        _asInt(target['is_site_admin']) != 1;
  }

  /// Removing an administrator clears all delegated rights. A delegated actor
  /// may dismiss only targets whose current rights do not exceed their own.
  static bool canRemoveAdminTarget({
    required Map<String, dynamic> target,
    required Map<String, dynamic> actorPermissions,
    required bool actorIsSuper,
    required String roomType,
  }) {
    if (!canManageAdminTarget(target)) return false;
    if (actorIsSuper) return true;
    const permissionKeys = <String>[
      'can_manage_info',
      'can_ban',
      'can_mute',
      'can_delete_messages',
      'can_pin_messages',
      'can_post_messages',
      'can_edit_messages',
      'can_manage_admins',
      'can_invite_users',
    ];
    for (final key in permissionKeys) {
      if (roomType == 'channel' && key == 'can_mute') continue;
      if (_asInt(target[key]) == 1 && _asInt(actorPermissions[key]) != 1) {
        return false;
      }
    }
    return true;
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

  static int _asInt(dynamic value, {int fallback = 0}) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? fallback;
  }

  static int? _nullableInt(dynamic value) {
    final parsed = int.tryParse((value ?? '').toString());
    return parsed == null || parsed <= 0 ? null : parsed;
  }

  static bool _asBool(dynamic value) {
    return value == true || value.toString() == '1';
  }
}

class _AdminTitleCacheEntry {
  final DateTime fetchedAt;
  final Map<int, String> titles;

  const _AdminTitleCacheEntry({
    required this.fetchedAt,
    required this.titles,
  });
}

class ZenoraRoomMemberPage {
  final int roomId;
  final List<Map<String, dynamic>> users;
  final int total;
  final int totalMembers;
  final bool hasMore;
  final int? nextCursor;
  final bool canManage;
  final bool canModerate;
  final bool canViewMuted;
  final Map<String, dynamic> myPermissions;
  final bool requiresQuery;
  final int maxSelection;

  const ZenoraRoomMemberPage({
    required this.roomId,
    required this.users,
    required this.total,
    required this.totalMembers,
    required this.hasMore,
    required this.nextCursor,
    required this.canManage,
    required this.canModerate,
    required this.canViewMuted,
    required this.myPermissions,
    this.requiresQuery = false,
    this.maxSelection = 50,
  });

  factory ZenoraRoomMemberPage.fromJson(Map<String, dynamic> json) {
    return ZenoraRoomMemberPage(
      roomId: ZenoraRoomMembersRepository._asInt(json['room_id']),
      users: ZenoraRoomMembersRepository._listOfMaps(json['users']),
      total: ZenoraRoomMembersRepository._asInt(json['total']),
      totalMembers: ZenoraRoomMembersRepository._asInt(json['total_members']),
      hasMore: ZenoraRoomMembersRepository._asBool(json['has_more']),
      nextCursor: ZenoraRoomMembersRepository._nullableInt(json['next_cursor']),
      canManage: ZenoraRoomMembersRepository._asBool(json['can_manage']),
      canModerate: ZenoraRoomMembersRepository._asBool(json['can_moderate']),
      canViewMuted:
          ZenoraRoomMembersRepository._asBool(json['can_view_muted']),
      myPermissions: ZenoraRoomMembersRepository._asMap(json['my_permissions']),
    );
  }
}

class ZenoraRoomAdminPage {
  final int roomId;
  final String view;
  final List<Map<String, dynamic>> admins;
  final int total;
  final bool hasMore;
  final int? nextCursor;
  final Map<String, dynamic> myPermissions;

  const ZenoraRoomAdminPage({
    required this.roomId,
    required this.view,
    required this.admins,
    required this.total,
    required this.hasMore,
    required this.nextCursor,
    required this.myPermissions,
  });

  factory ZenoraRoomAdminPage.fromJson(Map<String, dynamic> json) {
    return ZenoraRoomAdminPage(
      roomId: ZenoraRoomMembersRepository._asInt(json['room_id']),
      view: (json['view'] ?? '').toString(),
      admins: ZenoraRoomMembersRepository._listOfMaps(json['admins']),
      total: ZenoraRoomMembersRepository._asInt(json['total']),
      hasMore: ZenoraRoomMembersRepository._asBool(json['has_more']),
      nextCursor: ZenoraRoomMembersRepository._nullableInt(json['next_cursor']),
      myPermissions: ZenoraRoomMembersRepository._asMap(json['my_permissions']),
    );
  }
}
