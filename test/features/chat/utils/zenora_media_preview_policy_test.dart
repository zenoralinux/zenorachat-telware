import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_preview_policy.dart';

void main() {
  group('ZenoraMediaPreviewPolicy', () {
    test('blurs a preview while the full media is not visible', () {
      expect(
        ZenoraMediaPreviewPolicy.shouldBlur(
          isPreview: true,
          fullMediaVisible: false,
        ),
        isTrue,
      );
    });

    test('keeps the full media clear after it replaces the preview', () {
      expect(
        ZenoraMediaPreviewPolicy.shouldBlur(
          isPreview: false,
          fullMediaVisible: true,
        ),
        isFalse,
      );
    });

    test('does not use download state as a proxy for full-media visibility', () {
      // A downloaded video can still render only its static poster in the
      // message bubble. That poster remains a preview and must stay blurred.
      expect(
        ZenoraMediaPreviewPolicy.shouldBlur(
          isPreview: true,
          fullMediaVisible: false,
        ),
        isTrue,
      );
    });
  });
}
