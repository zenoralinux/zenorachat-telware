import 'package:flutter/material.dart';

/// Stable avatar identity colors shared with ZenoraChat Web's app.js palette.
///
/// Web derives the color from the identity key using JavaScript's signed
/// 32-bit hash semantics. Keep the palette order and hash implementation in
/// sync with the web client; do not use the app theme's accent color here.
class ZenoraAvatarAccent {
  ZenoraAvatarAccent._();

  static const List<String> _palette = <String>[
    '#2b7de9',
    '#1f9d8a',
    '#7f6af2',
    '#c76b00',
    '#c2558f',
    '#3a9d4f',
    '#0f8fb7',
    '#a752d9',
    '#d05b5b',
    '#4b7fd4',
    '#aa7d2f',
    '#1f6d95',
  ];

  /// Matches Web getUserAccent(): identity is the server user ID.
  static Color forUserId(Object? userId) {
    final key = (userId ?? '').toString().trim();
    return forIdentityKey(key.isEmpty ? 'user' : key);
  }

  /// Matches Web getChatAccent(): "group:<id>" or "channel:<id>".
  static Color forChat({
    required String type,
    required Object? roomId,
  }) {
    final normalizedType = type.trim().isEmpty ? 'chat' : type.trim();
    final normalizedId = (roomId ?? '').toString().trim();
    final key = '$normalizedType:${normalizedId.isEmpty ? 'unknown' : normalizedId}';
    return forIdentityKey(key);
  }

  /// Resolves the stable identity key used for a message sender's name and avatar.
  ///
  /// A channel post mirrored into a group must use the source channel room ID,
  /// never the original author's user ID or the containing group's room ID.
  /// If the server omits that source ID, use one stable channel fallback rather
  /// than allowing a per-build random avatar color.
  static String? identityKeyForMessageSender({
    required String roomType,
    required Object? roomId,
    required Object? senderId,
    Object? senderType,
    Object? senderRoomId,
    bool isChannelGroupMirror = false,
  }) {
    final normalizedRoomType = roomType.trim().toLowerCase();
    final normalizedSenderType =
        (senderType ?? '').toString().trim().toLowerCase();
    final sourceRoomId = (senderRoomId ?? '').toString().trim();
    final currentRoomId = (roomId ?? '').toString().trim();

    if (normalizedSenderType == 'channel' || isChannelGroupMirror) {
      final channelRoomId = sourceRoomId.isNotEmpty && sourceRoomId != '0'
          ? sourceRoomId
          : normalizedRoomType == 'channel' &&
                  currentRoomId.isNotEmpty &&
                  currentRoomId != '0'
              ? currentRoomId
              : '';
      return channelRoomId.isEmpty ? 'channel:unknown' : 'channel:$channelRoomId';
    }

    if (normalizedRoomType == 'channel') {
      return currentRoomId.isEmpty || currentRoomId == '0'
          ? 'channel:unknown'
          : 'channel:$currentRoomId';
    }

    final normalizedSenderId = (senderId ?? '').toString().trim();
    if (normalizedSenderId.isEmpty || normalizedSenderId == '0') return null;
    return normalizedSenderId;
  }

  /// Computes the exact palette entry for an already-normalized web key.
  static Color forIdentityKey(String identityKey) {
    final key = identityKey.isEmpty ? 'unknown' : identityKey;
    final hash = _javascriptHashCodeUnits(key);
    final index = hash.abs() % _palette.length;
    return Color(int.parse(_palette[index].substring(1), radix: 16) | 0xFF000000);
  }

  /// Emulates JavaScript hashString(), including UTF-16 code units and
  /// signed 32-bit overflow from bitwise "| 0".
  static int _javascriptHashCodeUnits(String value) {
    var hash = 0;
    for (final codeUnit in value.codeUnits) {
      final unsigned = ((hash << 5) - hash + codeUnit) & 0xFFFFFFFF;
      hash = unsigned >= 0x80000000 ? unsigned - 0x100000000 : unsigned;
    }
    return hash;
  }
}
