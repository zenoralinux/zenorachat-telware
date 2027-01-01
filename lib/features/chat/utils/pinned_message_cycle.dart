/// Stable ordering helpers for the Telegram-style pinned-message carousel.
class PinnedMessageCycle {
  const PinnedMessageCycle._();

  /// Keeps the same next target when the authoritative pin list is refreshed.
  /// If that target was removed, the previous index is clamped to a valid row.
  static int preserveIndex({
    required List<String> previousIds,
    required List<String> nextIds,
    required int currentIndex,
  }) {
    if (nextIds.isEmpty) return 0;

    final currentId = currentIndex >= 0 && currentIndex < previousIds.length
        ? previousIds[currentIndex]
        : '';
    final preservedIndex = currentId.isEmpty ? -1 : nextIds.indexOf(currentId);
    if (preservedIndex >= 0) return preservedIndex;

    return currentIndex.clamp(0, nextIds.length - 1).toInt();
  }

  /// Advances from the message that was actually opened and wraps at the end.
  static int nextIndex({
    required List<String> messageIds,
    required int currentIndex,
    required String openedMessageId,
  }) {
    if (messageIds.isEmpty) return 0;

    final openedIndex = messageIds.indexOf(openedMessageId);
    final baseIndex = openedIndex >= 0
        ? openedIndex
        : currentIndex.clamp(0, messageIds.length - 1).toInt();
    return (baseIndex + 1) % messageIds.length;
  }
}
