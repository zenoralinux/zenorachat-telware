import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_forward_operation_id.dart';

void main() {
  group('Zenora forwarding operation storage key', () {
    test('is stable when the same message IDs are supplied in a new order', () {
      final first = buildZenoraForwardOperationStorageKey(
        sourceRoomId: 10,
        targetRoomId: 20,
        messageIds: [9, 3, 5],
      );
      final second = buildZenoraForwardOperationStorageKey(
        sourceRoomId: 10,
        targetRoomId: 20,
        messageIds: [5, 9, 3],
      );

      expect(first, second);
      expect(first, contains('10:20:3,5,9'));
    });

    test('changes when the source or destination changes', () {
      final baseline = buildZenoraForwardOperationStorageKey(
        sourceRoomId: 10,
        targetRoomId: 20,
        messageIds: [3, 5],
      );

      final changedDestination = buildZenoraForwardOperationStorageKey(
        sourceRoomId: 10,
        targetRoomId: 21,
        messageIds: [3, 5],
      );
      final changedSource = buildZenoraForwardOperationStorageKey(
        sourceRoomId: 11,
        targetRoomId: 20,
        messageIds: [3, 5],
      );

      expect(changedDestination, isNot(baseline));
      expect(changedSource, isNot(baseline));
    });

    test('rejects invalid and duplicate message identifiers', () {
      expect(
        () => buildZenoraForwardOperationStorageKey(
          sourceRoomId: 10,
          targetRoomId: 20,
          messageIds: [3, 3],
        ),
        throwsArgumentError,
      );
      expect(
        () => buildZenoraForwardOperationStorageKey(
          sourceRoomId: 10,
          targetRoomId: 20,
          messageIds: [0],
        ),
        throwsArgumentError,
      );
    });
  });
}
