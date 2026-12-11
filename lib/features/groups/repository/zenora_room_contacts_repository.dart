import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/utils/presence_status_label.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

class ZenoraRoomContactsPage {
  const ZenoraRoomContactsPage({
    required this.users,
    required this.hasMore,
    required this.nextCursor,
    required this.maxSelection,
  });

  final List<UserModel> users;
  final bool hasMore;
  final int? nextCursor;
  final int maxSelection;
}

/// Uses the account contacts saved on ZenoraChat Web rather than Telware's
/// unrelated device-address-book or legacy global-search state.
class ZenoraRoomContactsRepository {
  ZenoraRoomContactsRepository({ZenoraApiClient? apiClient})
      : _api = apiClient ?? ZenoraApiClient.instance;

  final ZenoraApiClient _api;

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  String _string(dynamic value, [String fallback = '']) =>
      value == null ? fallback : value.toString();

  bool _bool(dynamic value) => value == true || value == 1 || value.toString() == '1';

  UserModel _toUser(Map<String, dynamic> row) {
    final username = _string(row['username'], 'user');
    final customName = _string(row['custom_name']).trim();
    final displayName = _string(row['display_name']).trim();
    final fullName = customName.isNotEmpty
        ? customName
        : displayName.isNotEmpty
            ? displayName
            : username;
    final nameParts = fullName.split(RegExp(r'\s+'));
    final avatarPath = _string(row['avatar_path']).trim();
    final avatarUrl = _string(row['avatar_url']).trim();
    final photo = _api.avatarThumbnailUrl(
      avatarPath.isNotEmpty ? avatarPath : avatarUrl,
    );

    return UserModel(
      id: _string(row['id'] ?? row['user_id']),
      username: username,
      screenFirstName:
          nameParts.isEmpty || nameParts.first.isEmpty ? username : nameParts.first,
      screenLastName: nameParts.length > 1 ? nameParts.skip(1).join(' ') : '',
      email: '',
      photo: photo.isEmpty ? null : photo,
      status: _bool(row['is_online']) ? 'online' : 'offline',
      lastSeenAt: parseLastSeenAt(row['last_seen_unix'], value: row['last_seen_at']),
      accountStatus: 'active',
      bio: '',
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: '',
      isAdmin: false,
    );
  }

  Future<ZenoraRoomContactsPage> fetchPage({
    String scope = 'contacts',
    String query = '',
    int? beforeId,
    int limit = 40,
  }) async {
    final normalizedScope = scope.toLowerCase() == 'all' ? 'all' : 'contacts';
    final response = await _api.dio.get(
      'room_create_contacts.php',
      queryParameters: <String, dynamic>{
        'scope': normalizedScope,
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (beforeId != null && beforeId > 0) 'before_id': beforeId,
        'limit': limit.clamp(10, 50),
      },
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        _string(payload['error'], 'CONTACTS_UNAVAILABLE'),
        response.statusCode,
      );
    }
    final rawUsers = payload['users'];
    final users = rawUsers is List
        ? rawUsers.map((item) => _toUser(_map(item))).toList()
        : <UserModel>[];
    return ZenoraRoomContactsPage(
      users: users,
      hasMore: _bool(payload['has_more']),
      nextCursor: int.tryParse(_string(payload['next_cursor'])),
      maxSelection: int.tryParse(_string(payload['max_selection'])) ?? 50,
    );
  }

  Future<Map<String, dynamic>> checkPublicUsername(String username) async {
    final response = await _api.dio.get(
      'room_create_username_check.php',
      queryParameters: <String, dynamic>{'username': username.trim()},
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        _string(payload['error'], 'USERNAME_CHECK_UNAVAILABLE'),
        response.statusCode,
      );
    }
    return <String, dynamic>{
      'valid': _bool(payload['valid']),
      'available': _bool(payload['available']),
      'error': _string(payload['error']),
    };
  }
}
