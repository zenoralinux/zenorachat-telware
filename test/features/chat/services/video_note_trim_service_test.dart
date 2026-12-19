import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_trim_service.dart';

void main() {
  group('VideoNoteTrimService range validation', () {
    test('accepts a valid selection inside the recording', () {
      expect(
        VideoNoteTrimService.isValidRange(
          startMilliseconds: 500,
          endMilliseconds: 2500,
          durationMilliseconds: 4000,
        ),
        isTrue,
      );
    });

    test('rejects a selection shorter than the minimum trim range', () {
      expect(
        VideoNoteTrimService.isValidRange(
          startMilliseconds: 500,
          endMilliseconds: 700,
          durationMilliseconds: 4000,
        ),
        isFalse,
      );
    });

    test('rejects negative and out-of-bounds selections', () {
      expect(
        VideoNoteTrimService.isValidRange(
          startMilliseconds: -1,
          endMilliseconds: 1200,
          durationMilliseconds: 4000,
        ),
        isFalse,
      );
      expect(
        VideoNoteTrimService.isValidRange(
          startMilliseconds: 300,
          endMilliseconds: 4500,
          durationMilliseconds: 4000,
        ),
        isFalse,
      );
    });

    test('selects a real preview frame near the middle of the trimmed range', () {
      expect(
        VideoNoteTrimService.thumbnailIndexForRange(
          startMilliseconds: 2000,
          endMilliseconds: 6000,
          durationMilliseconds: 10000,
          frameCount: 11,
        ),
        4,
      );
    });
  });
}
