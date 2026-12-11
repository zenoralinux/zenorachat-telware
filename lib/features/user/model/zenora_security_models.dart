import 'dart:typed_data';

class ZenoraSecurityUser {
  const ZenoraSecurityUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.chatId,
    required this.role,
    required this.isVerified,
    required this.avatarPath,
    required this.blockedAt,
    this.avatarBytes,
  });

  final int id;
  final String username;
  final String displayName;
  final String chatId;
  final String role;
  final bool isVerified;
  final String avatarPath;
  final String blockedAt;
  final Uint8List? avatarBytes;

  String get title {
    final name = displayName.trim();
    if (name.isNotEmpty) return name;
    if (username.trim().isNotEmpty) return username.trim();
    return 'ZenoraChat user';
  }

  String get handle {
    final value = chatId.trim().isNotEmpty ? chatId.trim() : username.trim();
    return value.isEmpty ? '' : '@$value';
  }

  factory ZenoraSecurityUser.fromMap(
    Map<String, dynamic> json, {
    String idField = 'id',
    Uint8List? avatarBytes,
  }) {
    String value(dynamic raw) => raw == null ? '' : raw.toString();
    int number(dynamic raw) => int.tryParse(value(raw)) ?? 0;
    bool flag(dynamic raw) =>
        raw == true || raw == 1 || raw == '1' || raw == 'true';

    return ZenoraSecurityUser(
      id: number(json[idField] ?? json['id'] ?? json['user_id']),
      username: value(json['username']),
      displayName: value(json['display_name']).trim(),
      chatId: value(json['chat_id']).trim(),
      role: value(json['role']),
      isVerified: flag(json['is_verified']),
      avatarPath: value(json['avatar_path']),
      blockedAt: value(json['blocked_at'] ?? json['contact_created_at']),
      avatarBytes: avatarBytes,
    );
  }
}

class ActiveSession {
  const ActiveSession({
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

  factory ActiveSession.fromMap(Map<String, dynamic> json) {
    String value(dynamic raw) => raw == null ? '' : raw.toString();
    final current = json['is_current'];
    return ActiveSession(
      id: int.tryParse(value(json['id'])) ?? 0,
      isCurrent: current == true || current == 1 || current == '1' || current == 'true',
      deviceName: value(json['device_name']),
      browser: value(json['browser']),
      platform: value(json['platform']),
      ipAddress: value(json['ip_address']),
      createdAt: value(json['created_at']),
      lastActiveAt: value(json['last_active_at']),
    );
  }
}
