import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/pinned_message_cycle.dart';

void main() {
  group('PinnedMessageCycle', () {
    test('advances through all pins and wraps to the first one', () {
      const ids = <String>['30', '20', '10'];

      var index = 0;
      index = PinnedMessageCycle.nextIndex(
        messageIds: ids,
        currentIndex: index,
        openedMessageId: ids[index],
      );
      expect(index, 1);

      index = PinnedMessageCycle.nextIndex(
        messageIds: ids,
        currentIndex: index,
        openedMessageId: ids[index],
      );
      expect(index, 2);

      index = PinnedMessageCycle.nextIndex(
        messageIds: ids,
        currentIndex: index,
        openedMessageId: ids[index],
      );
      expect(index, 0);
    });

    test('preserves the next target when the authoritative pin order changes', () {
      expect(
        PinnedMessageCycle.preserveIndex(
          previousIds: const <String>['30', '20', '10'],
          nextIds: const <String>['10', '30', '20'],
          currentIndex: 1,
        ),
        2,
      );
    });

    test('uses a valid fallback when the next target is removed', () {
      expect(
        PinnedMessageCycle.preserveIndex(
          previousIds: const <String>['30', '20', '10'],
          nextIds: const <String>['30', '10'],
          currentIndex: 1,
        ),
        1,
      );
      expect(
        PinnedMessageCycle.preserveIndex(
          previousIds: const <String>['30'],
          nextIds: const <String>[],
          currentIndex: 0,
        ),
        0,
      );
    });
  });
}
