import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/gif_message_layout.dart';

void main() {
  group('GIF message layout', () {
    test('preserves a landscape source ratio within bubble bounds', () {
      final size = GifMessageLayout.calculate(
        availableWidth: 380,
        screenWidth: 400,
        screenHeight: 900,
        sourceWidth: 640,
        sourceHeight: 360,
      );

      expect(size.width, lessThanOrEqualTo(340));
      expect(size.height, lessThanOrEqualTo(390));
      expect(size.width / size.height, closeTo(640 / 360, .0001));
    });

    test('bounds a portrait GIF by height without stretching it', () {
      final size = GifMessageLayout.calculate(
        availableWidth: 320,
        screenWidth: 360,
        screenHeight: 800,
        sourceWidth: 270,
        sourceHeight: 640,
      );

      expect(size.height, lessThanOrEqualTo(352));
      expect(size.width / size.height, closeTo(270 / 640, .0001));
    });

    test('uses a stable fallback ratio when media dimensions are missing', () {
      final size = GifMessageLayout.calculate(
        availableWidth: 280,
        screenWidth: 360,
        screenHeight: 800,
        sourceWidth: 0,
        sourceHeight: 0,
      );

      expect(size.width / size.height, closeTo(1.18, .0001));
    });
  });
}
