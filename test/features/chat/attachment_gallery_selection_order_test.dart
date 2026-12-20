import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_gallery_selection.dart';

void main() {
  group('reorderGallerySelection', () {
    test('moves an item toward the end using ReorderableListView indexes', () {
      final items = <String>['a', 'b', 'c', 'd'];

      reorderGallerySelection(items, 0, 4);

      expect(items, <String>['b', 'c', 'd', 'a']);
    });

    test('moves an item toward the beginning', () {
      final items = <String>['a', 'b', 'c', 'd'];

      reorderGallerySelection(items, 3, 1);

      expect(items, <String>['a', 'd', 'b', 'c']);
    });

    test('does not change the order for a no-op or invalid indexes', () {
      final items = <String>['a', 'b', 'c'];

      reorderGallerySelection(items, 1, 1);
      reorderGallerySelection(items, -1, 2);
      reorderGallerySelection(items, 1, 4);

      expect(items, <String>['a', 'b', 'c']);
    });
  });
}
