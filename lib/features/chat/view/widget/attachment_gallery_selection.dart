/// Reorders the selected media without changing the order of the gallery grid.
void reorderGallerySelection<T>(
  List<T> selectedItems,
  int oldIndex,
  int newIndex,
) {
  if (oldIndex < 0 ||
      oldIndex >= selectedItems.length ||
      newIndex < 0 ||
      newIndex > selectedItems.length) {
    return;
  }
  if (oldIndex < newIndex) newIndex -= 1;
  if (oldIndex == newIndex ||
      newIndex < 0 ||
      newIndex >= selectedItems.length) {
    return;
  }
  final item = selectedItems.removeAt(oldIndex);
  selectedItems.insert(newIndex, item);
}
