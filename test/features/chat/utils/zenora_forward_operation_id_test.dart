import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_forward_operation_id.dart';

void main() {
  group('Zenora forwarding operation ID', () {
    test('is stable when the same message IDs are supplied in a new order', () {
      final first = buildZenoraForwardOperationId(
        sourceRoomId: 10,
        targetRoomId: 20,
        messageIds: [9, 3, 5],
      );
      final second = buildZenoraForwardOperationId(
        sourceRoomId: 10,
        targetRoomId: 20,
        messageIds: [5, 9, 3],
      );

      expect(first, second);
      expect(first, hasLength(36));
    });

    test('changes when the source or destination changes', () {
      final baseline = buildZenoraForwardOperationId(
        sourceRoomId: 10,
        targetRoomId: 20,
        messageIds: [3, 5],
      );

      final changedDestination = buildZenoraForwardOperationId(
        sourceRoomId: 10,
        targetRoomId: 21,
        messageIds: [3, 5],
      );
      final changedSource = buildZenoraForwardOperationId(
        sourceRoomId: 11,
        targetRoomId: 20,
        messageIds: [3, 5],
      );

      expect(changedDestination, isNot(baseline));
      expect(changedSource, isNot(baseline));
    });

    test('rejects invalid and duplicate message identifiers', () {
      expect(
        () => buildZenoraForwardOperationId(
          sourceRoomId: 10,
          targetRoomId: 20,
          messageIds: [3, 3],
        ),
        throwsArgumentError,
      );
      expect(
        () => buildZenoraForwardOperationId(
          sourceRoomId: 10,
          targetRoomId: 20,
          messageIds: [0],
        ),
        throwsArgumentError,
      );
    });
  });
}
