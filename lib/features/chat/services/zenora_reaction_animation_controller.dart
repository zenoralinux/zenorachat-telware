import 'package:flutter/foundation.dart';

enum ZenoraReactionAnimationSource { local, remote }

@immutable
class ZenoraReactionAnimationEvent {
  const ZenoraReactionAnimationEvent({
    required this.messageId,
    required this.emoji,
    required this.sequence,
    required this.source,
  });

  final int messageId;
  final String emoji;
  final int sequence;
  final ZenoraReactionAnimationSource source;
}

/// Transient in-process UI events; reaction state remains server-authoritative.
class ZenoraReactionAnimationController {
  ZenoraReactionAnimationController._();

  static final ValueNotifier<ZenoraReactionAnimationEvent?> event =
      ValueNotifier<ZenoraReactionAnimationEvent?>(null);
  static int _sequence = 0;

  static void play({
    required int messageId,
    required String emoji,
    required ZenoraReactionAnimationSource source,
  }) {
    final normalizedEmoji = emoji.trim();
    if (messageId <= 0 || normalizedEmoji.isEmpty) return;
    _sequence++;
    event.value = ZenoraReactionAnimationEvent(
      messageId: messageId,
      emoji: normalizedEmoji,
      sequence: _sequence,
      source: source,
    );
  }
}
