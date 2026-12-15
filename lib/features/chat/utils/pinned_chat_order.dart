/// Pure helpers for Telegram-style reordering of the pinned chat section.
class PinnedChatOrder {
  const PinnedChatOrder._();

  /// Only a selected pinned chat can start a reorder gesture while the bulk
  /// selection toolbar is active. Saving temporarily locks the gesture.
  static bool canStartPinnedChatDrag({
    required bool isSelectionMode,
    required bool isSelected,
    required bool isSaving,
  }) =>
      isSelectionMode && isSelected && !isSaving;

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
