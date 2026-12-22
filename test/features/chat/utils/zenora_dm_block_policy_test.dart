import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_dm_block_policy.dart';

void main() {
  group('canSendZenoraDirectMessage', () {
    test('allows messages when neither user has blocked the other', () {
      expect(
        canSendZenoraDirectMessage(blockedByMe: false, blockedMe: false),
        isTrue,
      );
    });

    test('disables messages when the current user blocked the peer', () {
      expect(
        canSendZenoraDirectMessage(blockedByMe: true, blockedMe: false),
        isFalse,
      );
    });

    test('disables messages when the peer blocked the current user', () {
      expect(
        canSendZenoraDirectMessage(blockedByMe: false, blockedMe: true),
        isFalse,
      );
    });

    test('keeps messages disabled when both users blocked each other', () {
      expect(
        canSendZenoraDirectMessage(blockedByMe: true, blockedMe: true),
        isFalse,
      );
    });
  });
}
