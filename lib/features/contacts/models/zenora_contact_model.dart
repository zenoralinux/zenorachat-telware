import 'package:telware_cross_platform/core/models/user_model.dart';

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

  factory ZenoraContact.fromMap(
    Map<String, dynamic> map, {
    String Function(dynamic value)? resolveAvatar,
  }) {
    final rawId = map['user_id'] ?? map['id'];
    final userId = int.tryParse((rawId ?? '').toString()) ?? 0;
    final rawAvatar = (map['avatar_url'] ?? map['avatar_path'] ?? map['photo'] ?? '')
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
      isBot: _asBool(map['is_bot']),
      blockedByMe: _asBool(map['blocked_by_me']),
      blockedMe: _asBool(map['blocked_me']),
    );
  }

  UserModel toUserModel() {
    final resolvedName = title;
    final names = resolvedName.split(RegExp(r'\s+'));
    return UserModel(
      id: userId.toString(),
      username: username.isNotEmpty ? username : resolvedName,
      publicUsername: chatId,
      screenFirstName: names.isEmpty ? resolvedName : names.first,
      screenLastName: names.length > 1 ? names.skip(1).join(' ') : '',
      email: '',
      photo: avatarUrl.isEmpty ? null : avatarUrl,
      status: isOnline ? 'online' : 'offline',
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
