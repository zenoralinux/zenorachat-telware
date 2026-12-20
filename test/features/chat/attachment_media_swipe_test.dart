import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_media_swipe.dart';

void main() {
  group('attachment media swipe dismissal', () {
    test('supports a deliberate downward drag', () {
      expect(
        shouldDismissAttachmentSwipe(dragDistance: 150, velocity: 0),
        isTrue,
      );
    });

    test('supports a deliberate upward drag', () {
      expect(
        shouldDismissAttachmentSwipe(dragDistance: -150, velocity: 0),
        isTrue,
      );
    });

    test('supports a short, fast upward or downward fling', () {
      expect(
        shouldDismissAttachmentSwipe(dragDistance: 42, velocity: 950),
        isTrue,
      );
      expect(
        shouldDismissAttachmentSwipe(dragDistance: -42, velocity: -950),
        isTrue,
      );
    });

    test('does not dismiss after a short, slow movement', () {
      expect(
        shouldDismissAttachmentSwipe(dragDistance: 70, velocity: 250),
        isFalse,
      );
    });

    test('does not dismiss on a high velocity tap-sized movement', () {
      expect(
        shouldDismissAttachmentSwipe(dragDistance: 12, velocity: 1400),
        isFalse,
      );
    });
  });
}
