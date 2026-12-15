/// Pure helpers for Telegram-style reordering of the pinned chat section.
class PinnedChatOrder {
  const PinnedChatOrder._();

  /// Every pinned row can be dragged while multi-select is active. This
  /// matches Telegram: long-press selects the first chat, then taps select
  /// others while pinned rows remain draggable.
  static bool canStartPinnedChatDrag({
    required bool isSelectionMode,
    required bool isSaving,
  }) =>
      isSelectionMode && !isSaving;

  /// Applies the index semantics used by Flutter's SliverReorderableList.
  static List<T> reorder<T>(
    Iterable<T> items,
    int oldIndex,
    int newIndex,
  ) {
    final result = List<T>.of(items);
    if (oldIndex < 0 ||
        oldIndex >= result.length ||
        newIndex < 0 ||
        newIndex > result.length) {
      throw RangeError('Pinned chat reorder index is out of range.');
    }

    var destination = newIndex;
    if (oldIndex < destination) destination--;
    if (oldIndex == destination) return result;

    final moved = result.removeAt(oldIndex);
    result.insert(destination, moved);
    return result;
  }

  /// The existing move_pin_top API prepends submitted IDs in reverse order.
  /// Reverse the desired order so the server stores the exact visual order.
  static List<T> reverseForMoveToTop<T>(Iterable<T> orderedItems) =>
      List<T>.of(orderedItems.toList().reversed);
}
