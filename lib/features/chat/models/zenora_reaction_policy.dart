import 'dart:convert';

/// Mirrors Zenora Web's room-level reaction and emoji allowlist policy.
/// An empty allowlist means all emojis are available; the server remains
/// authoritative when a reaction is submitted.
class ZenoraReactionPolicy {
  const ZenoraReactionPolicy({
    this.enabled = true,
    this.allowedEmojis = const <String>[],
    this.canUseAnyEmoji = true,
    this.canReact = true,
  });

  final bool enabled;
  final List<String> allowedEmojis;
  final bool canUseAnyEmoji;
  final bool canReact;

  bool get isCustom => allowedEmojis.isNotEmpty && !canUseAnyEmoji;

  bool allows(String emoji) {
    if (!enabled || !canReact) return false;
    if (canUseAnyEmoji || allowedEmojis.isEmpty) return true;
    return allowedEmojis.contains(emoji.trim());
  }

  List<String> get quickReactionEmojis {
    if (!enabled || !canReact) return const <String>[];
    const defaults = <String>['👍', '❤️', '🔥', '👏', '😂', '😮', '😢', '🙏'];
    final candidates = <String>[...defaults, ...allowedEmojis];
    final unique = <String>[];
    for (final item in candidates) {
      final emoji = item.trim();
      if (emoji.isEmpty || unique.contains(emoji) || !allows(emoji)) continue;
      unique.add(emoji);
      if (unique.length == 6) break;
    }
    return List<String>.unmodifiable(unique);
  }

  factory ZenoraReactionPolicy.fromRoomProfile(
    Map<String, dynamic> profile, {
    required String currentUserId,
    bool isSiteAdmin = false,
  }) {
    final rawPermissions = profile['chat_permissions'];
    final permissions = rawPermissions is Map
        ? rawPermissions.map((key, value) => MapEntry(key.toString(), value))
        : <String, dynamic>{};
    final rawMine = profile['my_permissions'];
    final mine = rawMine is Map
        ? rawMine.map((key, value) => MapEntry(key.toString(), value))
        : <String, dynamic>{};
    final enabled = _asBool(
      permissions['allow_reactions'] ?? profile['allow_reactions'],
      fallback: true,
    );
    final rawAllowlist = profile['reaction_emoji_allowlist'] ??
        permissions['reaction_emoji_allowlist'];
    final ownerId = (profile['owner_user_id'] ?? '').toString().trim();
    final isRoomAdmin = _asBool(mine['is_super']) ||
        _asBool(mine['is_room_admin']);
    final isOwner = currentUserId.trim().isNotEmpty &&
        ownerId == currentUserId.trim();
    final canManage = isSiteAdmin ||
        _asBool(profile['can_manage']) ||
        isRoomAdmin ||
        isOwner;
    final isMember = _asBool(profile['is_member']) || canManage;
    final isBanned = _asBool(profile['is_banned']);
    final mayReact = isMember && (!isBanned || canManage);
    // Room managers retain management rights, but their reaction choices
    // follow the same room allowlist as every member. Platform admins keep
    // the global moderation bypass.
    final mayUseAny = isSiteAdmin;
    // A missing/empty allowlist means the room uses the server's default
    // reaction set. A malformed configured value is different: fail closed
    // until the room profile can be fetched again instead of silently
    // treating corrupted policy data as unrestricted.
    final malformedAllowlist = _isMalformedAllowlist(rawAllowlist);
    return ZenoraReactionPolicy(
      enabled: enabled,
      allowedEmojis: List<String>.unmodifiable(_parseAllowlist(rawAllowlist)),
      canUseAnyEmoji: mayUseAny,
      canReact: mayReact && (isSiteAdmin || !malformedAllowlist),
    );
  }

  static bool _isMalformedAllowlist(dynamic raw) {
    if (raw == null) return false;
    if (raw is String) {
      if (raw.trim().isEmpty) return false;
      try {
        final decoded = jsonDecode(raw);
        return decoded is! List;
      } catch (_) {
        return true;
      }
    }
    if (raw is! List) return true;
    return raw.any((item) => item is! String || item.trim().isEmpty);
  }

  static List<String> _parseAllowlist(dynamic raw) {
    dynamic value = raw;
    if (value is String && value.trim().isNotEmpty) {
      try {
        value = jsonDecode(value);
      } catch (_) {
        return const <String>[];
      }
    }
    if (value is! List) return const <String>[];
    final result = <String>[];
    for (final item in value) {
      if (item is! String) continue;
      final emoji = item.trim();
      if (emoji.isEmpty || result.contains(emoji)) continue;
      result.add(emoji);
      if (result.length >= 64) break;
    }
    return result;
  }

  static bool _asBool(dynamic value, {bool fallback = false}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final normalized = value.toString().trim().toLowerCase();
    if (normalized == '1' || normalized == 'true' || normalized == 'yes') {
      return true;
    }
    if (normalized == '0' || normalized == 'false' || normalized == 'no' || normalized.isEmpty) {
      return false;
    }
    return fallback;
  }
}
