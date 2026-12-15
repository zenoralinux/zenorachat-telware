import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/pinned_chat_order.dart';

void main() {
  group('PinnedChatOrder', () {
    test('allows dragging only a selected pinned chat during multi-select', () {
      expect(PinnedChatOrder.canStartPinnedChatDrag(isSelectionMode: true, isSelected: true, isSaving: false), isTrue);
    });
    test('does not start a drag outside selection mode', () {
      expect(PinnedChatOrder.canStartPinnedChatDrag(isSelectionMode: false, isSelected: true, isSaving: false), isFalse);
    });
    test('unselected pinned chats remain available for long-press selection', () {
      expect(PinnedChatOrder.canStartPinnedChatDrag(isSelectionMode: true, isSelected: false, isSaving: false), isFalse);
    });
    test('locks pinned drag while the new order is being saved', () {
      expect(PinnedChatOrder.canStartPinnedChatDrag(isSelectionMode: true, isSelected: true, isSaving: true), isFalse);
    });

    test('reorders down using SliverReorderableList index semantics', () {
      expect(
        PinnedChatOrder.reorder<String>(
          <String>['a', 'b', 'c'],
          0,
          3,
        ),
        <String>['b', 'c', 'a'],
      );
    });

    test('reorders up without changing unaffected item order', () {
      expect(
        PinnedChatOrder.reorder<String>(
          <String>['a', 'b', 'c'],
          2,
          0,
        ),
        <String>['c', 'a', 'b'],
      );
    });

    test('keeps order unchanged when destination is the current position', () {
      expect(
        PinnedChatOrder.reorder<String>(
          <String>['a', 'b', 'c'],
          1,
          2,
        ),
        <String>['a', 'b', 'c'],
      );
    });

    test('reverses desired order for move_pin_top server semantics', () {
      expect(
        PinnedChatOrder.reverseForMoveToTop<String>(
          <String>['a', 'b', 'c'],
        ),
        <String>['c', 'b', 'a'],
      );
    });

    test('rejects invalid source and destination indices', () {
      expect(
        () => PinnedChatOrder.reorder<String>(<String>['a'], -1, 0),
        throwsRangeError,
      );
      expect(
        () => PinnedChatOrder.reorder<String>(<String>['a'], 0, 2),
        throwsRangeError,
      );
    });
  });
}
