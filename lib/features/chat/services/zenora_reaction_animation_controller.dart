import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

enum ZenoraReactionAnimationSource { local, remote }

@immutable
class ZenoraReactionAnimationEvent {
  const ZenoraReactionAnimationEvent({
    required this.messageId,
    required this.emoji,
    required this.sequence,
    required this.source,
    required this.createdAt,
    this.sourceGlobalPosition,
  });

  final int messageId;
  final String emoji;
  final int sequence;
  final ZenoraReactionAnimationSource source;
  final DateTime createdAt;

  /// Global pointer position captured by the reaction picker.
  final Offset? sourceGlobalPosition;
}

/// Transient in-process UI events; reaction state remains server-authoritative.
class ZenoraReactionAnimationController {
  ZenoraReactionAnimationController._();

  static final ValueNotifier<ZenoraReactionAnimationEvent?> event =
      ValueNotifier<ZenoraReactionAnimationEvent?>(null);
  static int _sequence = 0;
  static final Set<int> _claimedSequences = <int>{};

  /// Lets exactly one matching, newly mounted reaction chip consume a recent event.
  static bool claim(ZenoraReactionAnimationEvent candidate) {
    if (DateTime.now().difference(candidate.createdAt) >
        const Duration(milliseconds: 1600)) {
      return false;
    }
    if (!_claimedSequences.add(candidate.sequence)) return false;
    if (_claimedSequences.length > 128) {
      _claimedSequences.remove(_claimedSequences.first);
    }
    return true;
  }

  static void play({
    required int messageId,
    required String emoji,
    required ZenoraReactionAnimationSource source,
    Offset? sourceGlobalPosition,
  }) {
    final normalizedEmoji = emoji.trim();
    if (messageId <= 0 || normalizedEmoji.isEmpty) return;
    _sequence++;
    event.value = ZenoraReactionAnimationEvent(
      messageId: messageId,
      emoji: normalizedEmoji,
      sequence: _sequence,
      source: source,
      createdAt: DateTime.now(),
      sourceGlobalPosition: sourceGlobalPosition,
    );
  }
}
