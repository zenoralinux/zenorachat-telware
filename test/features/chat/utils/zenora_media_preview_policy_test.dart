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

    test('uses the URL of the rendered fallback thumbnail, not only previewUrl', () {
      expect(
        ZenoraMediaPreviewPolicy.shouldBlurImage(
          previewUrl: 'https://cdn.example.test/legacy-thumbnail.jpg',
          fullMediaVisible: false,
        ),
        isTrue,
      );
      expect(
        ZenoraMediaPreviewPolicy.shouldBlurImage(
          previewUrl: '',
          fullMediaVisible: false,
        ),
        isFalse,
      );
    });

    test('keeps a fully rendered local photo clear', () {
      expect(
        ZenoraMediaPreviewPolicy.shouldBlurImage(
          previewUrl: 'https://cdn.example.test/preview.jpg',
          fullMediaVisible: true,
        ),
        isFalse,
      );
    });

    test('a downloaded video poster remains a preview until playback is shown', () {
      expect(
        ZenoraMediaPreviewPolicy.shouldBlurImage(
          previewUrl: 'https://cdn.example.test/poster.jpg',
          fullMediaVisible: false,
        ),
        isTrue,
      );
    });

    test('retains the Web blur strengths for each preview surface', () {
      expect(ZenoraMediaPreviewPolicy.photoBlurSigma, 14);
      expect(ZenoraMediaPreviewPolicy.albumPhotoBlurSigma, 1.2);
      expect(ZenoraMediaPreviewPolicy.motionBlurSigma, 1.4);
    });
  });
}
