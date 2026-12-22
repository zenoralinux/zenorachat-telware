import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/utils/presence_status_label.dart';

class ZenoraContact {
  const ZenoraContact({
    required this.userId,
    required this.customName,
    required this.displayName,
    required this.username,
    required this.chatId,
    required this.avatarUrl,
    required this.isOnline,
    required this.isVerified,
    this.lastSeenAt,
    this.presenceVisible = true,
    this.isBot = false,
    this.blockedByMe = false,
    this.blockedMe = false,
  });

  final int userId;
  final String customName;
  final String displayName;
  final String username;
  final String chatId;
  final String avatarUrl;
  final bool isOnline;
  final bool isVerified;
  final DateTime? lastSeenAt;
  final bool presenceVisible;
  final bool isBot;
  final bool blockedByMe;
  final bool blockedMe;

  String get title {
    final alias = customName.trim();
    if (alias.isNotEmpty) return alias;
    final name = displayName.trim();
    if (name.isNotEmpty) return name;
    return username.trim().isNotEmpty ? username.trim() : 'ZenoraChat user';
  }

  String get handle {
    final publicHandle = chatId.trim();
    if (publicHandle.isNotEmpty) return '@$publicHandle';
    final privateHandle = username.trim();
    return privateHandle.isNotEmpty ? '@$privateHandle' : '';
  }

  /// Uses only the timestamp when the API confirms that presence is visible.
  /// A privacy-restricted status is intentionally reduced to a broad label.
  String get presenceLabel {
    if (isOnline) return 'online';
    if (!presenceVisible) return 'last seen recently';
    return presenceStatusLabel(
      isOnline: false,
      lastSeenAt: lastSeenAt,
    );
  }

  factory ZenoraContact.fromMap(
    Map<String, dynamic> map, {
    String Function(dynamic value)? resolveAvatar,
  }) {
    final rawId = map['user_id'] ?? map['id'];
    final userId = int.tryParse((rawId ?? '').toString()) ?? 0;
    final rawAvatar =
        (map['avatar_url'] ?? map['avatar_path'] ?? map['photo'] ?? '')
            .toString()
            .trim();
    final avatar = rawAvatar.isEmpty
        ? ''
        : (resolveAvatar?.call(rawAvatar) ?? rawAvatar);
    return ZenoraContact(
      userId: userId,
      customName: (map['custom_name'] ?? '').toString(),
      displayName: (map['display_name'] ?? map['name'] ?? '').toString(),
      username: (map['username'] ?? '').toString(),
      chatId: (map['chat_id'] ?? '').toString(),
      avatarUrl: avatar,
      isOnline: _asBool(map['is_online']),
      isVerified: _asBool(map['is_verified']),
      lastSeenAt: parseLastSeenAt(
        map['last_seen_unix'],
        value: map['last_seen_at'],
      ),
      // Older API deployments did not return this field. Preserve their
      // previous offline behavior until the privacy-aware response is deployed.
      presenceVisible: map['presence_visible'] == null
          ? true
          : _asBool(map['presence_visible']),
      isBot: _asBool(map['is_bot']),
      blockedByMe: _asBool(map['blocked_by_me']),
      blockedMe: _asBool(map['blocked_me']),
    );
  }

  UserModel toUserModel() {
    final resolvedName = title;
    final names = resolvedName.split(RegExp(r'\\s+'));
    return UserModel(
      id: userId.toString(),
      username: username.isNotEmpty ? username : resolvedName,
      publicUsername: chatId,
      screenFirstName: names.isEmpty ? resolvedName : names.first,
      screenLastName: names.length > 1 ? names.skip(1).join(' ') : '',
      email: '',
      photo: avatarUrl.isEmpty ? null : avatarUrl,
      status: isOnline ? 'online' : 'offline',
      lastSeenAt: lastSeenAt,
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
      accountStatus: 'active',
    );
  }

  static bool _asBool(dynamic value) =>
      value == true || value == 1 || value == '1' || value == 'true';
}
