import 'dart:convert';

/// Mirrors Zenora Web's room-level reaction and emoji allowlist policy.
/// An empty allowlist means all emojis are available; the server remains
/// authoritative when a reaction is submitted.
class ZenoraReactionPolicy {
  const ZenoraReactionPolicy({
    this.enabled = true,
    this.allowedEmojis = const <String>[],
    this.canUseAnyEmoji = true,
  });

  final bool enabled;
  final List<String> allowedEmojis;
  final bool canUseAnyEmoji;

  bool get isCustom => allowedEmojis.isNotEmpty && !canUseAnyEmoji;

  bool allows(String emoji) {
    if (!enabled) return false;
    if (canUseAnyEmoji || allowedEmojis.isEmpty) return true;
    return allowedEmojis.contains(emoji.trim());
  }

  List<String> get quickReactionEmojis {
    if (!enabled) return const <String>[];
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
    final mayUseAny = isSiteAdmin ||
        _asBool(profile['can_manage']) ||
        _asBool(mine['is_super']) ||
        _asBool(mine['is_room_admin']) ||
        (currentUserId.trim().isNotEmpty &&
            ownerId == currentUserId.trim());
    return ZenoraReactionPolicy(
      enabled: enabled,
      allowedEmojis: List<String>.unmodifiable(_parseAllowlist(rawAllowlist)),
      canUseAnyEmoji: mayUseAny,
    );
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
