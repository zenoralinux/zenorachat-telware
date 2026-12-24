import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_aspect_ratio.dart';

void main() {
  group('ZenoraMediaAspectRatio', () {
    test('preserves portrait, landscape and square source ratios', () {
      expect(
        ZenoraMediaAspectRatio.fromDimensions(width: 1080, height: 1920),
        closeTo(9 / 16, 0.0001),
      );
      expect(
        ZenoraMediaAspectRatio.fromDimensions(width: 1920, height: 1080),
        closeTo(16 / 9, 0.0001),
      );
      expect(
        ZenoraMediaAspectRatio.fromDimensions(width: 1080, height: 1080),
        1,
      );
    });

    test('uses the fallback only when dimensions are missing or invalid', () {
      expect(
        ZenoraMediaAspectRatio.fromDimensions(
          width: 0,
          height: 1920,
          fallback: 16 / 9,
        ),
        closeTo(16 / 9, 0.0001),
      );
      expect(
        ZenoraMediaAspectRatio.fromDimensions(
          width: double.infinity,
          height: 1080,
          fallback: 1,
        ),
        1,
      );
    });

    test('ignores cropped tiny thumbnails as a source of video ratio', () {
      expect(
        ZenoraMediaAspectRatio.hasUsefulPosterDimensions(width: 30, height: 30),
        isFalse,
      );
      expect(
        ZenoraMediaAspectRatio.hasUsefulPosterDimensions(width: 48, height: 27),
        isFalse,
      );
      expect(
        ZenoraMediaAspectRatio.hasUsefulPosterDimensions(width: 200, height: 112),
        isTrue,
      );
    });

    test('applies display rotation for 90 and 270 degree video tracks', () {
      expect(
        ZenoraMediaAspectRatio.orientedDimensions(
          width: 1920,
          height: 1080,
          rotationCorrection: 90,
        ),
        (width: 1080, height: 1920),
      );
      expect(
        ZenoraMediaAspectRatio.orientedDimensions(
          width: 1920,
          height: 1080,
          rotationCorrection: 270,
        ),
        (width: 1080, height: 1920),
      );
      expect(
        ZenoraMediaAspectRatio.orientedDimensions(
          width: 1920,
          height: 1080,
          rotationCorrection: 180,
        ),
        (width: 1920, height: 1080),
      );
    });
  });
}
