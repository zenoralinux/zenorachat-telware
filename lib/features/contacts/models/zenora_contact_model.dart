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
    this.accountType = 'user',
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
  final String accountType;
  final bool blockedByMe;

  bool get isReservedSystemAccount =>
      accountType != 'user' ||
      accountTypeForIdentity(
            username: username,
            chatId: chatId,
            isBot: isBot,
          ) !=
          'user';

  static String accountTypeForIdentity({
    String username = '',
    String chatId = '',
    String accountType = '',
    bool isBot = false,
  }) {
    final explicit = accountType.trim().toLowerCase();
    if (explicit == 'service_notification' || explicit == 'bot') {
      return explicit;
    }
    String normalize(String value) =>
        value.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    final identities = <String>{normalize(username), normalize(chatId)};
    if (identities.contains('zenora_official')) return 'service_notification';
    if (identities.contains('stickerbot') || isBot) return 'bot';
    return 'user';
  }
  final bool blockedMe;

  String get title {
    final alias = customName.trim();
    if (alias.isNotEmpty) return alias;
    final name = displayName.trim();
    if (name.isNotEmpty) return name;
    return username.trim().isNotEmpty ? username.trim() : 'ZenoraChat user';
  }

  String get handle {
    if (isReservedSystemAccount) return '';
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
    final rawUsername = (map['username'] ?? '').toString();
    final rawChatId = (map['chat_id'] ?? '').toString();
    final rawAvatar =
        (map['avatar_url'] ?? map['avatar_path'] ?? map['photo'] ?? '')
            .toString()
            .trim();
    final avatar = rawAvatar.isEmpty
        ? ''
        : (resolveAvatar?.call(rawAvatar) ?? rawAvatar);
    final accountType = accountTypeForIdentity(
      username: rawUsername,
      chatId: rawChatId,
      accountType: (map['account_type'] ?? '').toString(),
      isBot: _asBool(map['is_bot']),
    );
    return ZenoraContact(
      userId: userId,
      customName: (map['custom_name'] ?? '').toString(),
      displayName: (map['display_name'] ?? map['name'] ?? '').toString(),
      username: accountType == 'user' ? rawUsername : '',
      chatId: rawChatId,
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
      isBot: accountType == 'bot',
      accountType: accountType,
      blockedByMe: _asBool(map['blocked_by_me']),
      blockedMe: _asBool(map['blocked_me']),
    );
  }

  UserModel toUserModel() {
    final resolvedName = title;
    final names = resolvedName.split(RegExp(r'\s+'));
    return UserModel(
      id: userId.toString(),
      username: accountType == 'bot'
          ? 'stickerbot'
          : accountType == 'service_notification'
              ? 'zenora_official'
              : (username.isNotEmpty ? username : resolvedName),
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
