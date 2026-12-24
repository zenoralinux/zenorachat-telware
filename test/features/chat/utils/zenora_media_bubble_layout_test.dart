import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_bubble_layout.dart';

void main() {
  group('ZenoraMediaBubbleLayout', () {
    test('preserves the selected width while height follows source ratio', () {
      final square = ZenoraMediaBubbleLayout.fromViewport(
        viewportWidth: 400,
        widthFraction: .72,
        minWidth: 180,
        maxWidth: 310,
        aspectRatio: 1,
      );
      final portrait = ZenoraMediaBubbleLayout.fromViewport(
        viewportWidth: 400,
        widthFraction: .72,
        minWidth: 180,
        maxWidth: 310,
        aspectRatio: 9 / 16,
      );
      final landscape = ZenoraMediaBubbleLayout.fromViewport(
        viewportWidth: 400,
        widthFraction: .72,
        minWidth: 180,
        maxWidth: 310,
        aspectRatio: 16 / 9,
      );

      expect(square.width, 288);
      expect(portrait.width, square.width);
      expect(landscape.width, square.width);
      expect(portrait.height, closeTo(512, .001));
      expect(landscape.height, closeTo(162, .001));
    });

    test('uses the original image ratio without clamping portrait or landscape', () {
      expect(
        ZenoraMediaBubbleLayout.ratioForDimensions(width: 1080, height: 1920),
        closeTo(9 / 16, .000001),
      );
      expect(
        ZenoraMediaBubbleLayout.ratioForDimensions(width: 3840, height: 1080),
        closeTo(3840 / 1080, .000001),
      );
    });

    test('falls back safely when dimensions are missing or invalid', () {
      expect(
        ZenoraMediaBubbleLayout.ratioForDimensions(
          width: 0,
          height: 1920,
          fallback: 16 / 9,
        ),
        16 / 9,
      );
      expect(
        ZenoraMediaBubbleLayout.fit(width: 200, aspectRatio: 0).height,
        200,
      );
    });

    test('keeps the existing narrow viewport width cap', () {
      final size = ZenoraMediaBubbleLayout.fromViewport(
        viewportWidth: 320,
        widthFraction: .72,
        minWidth: 180,
        maxWidth: 310,
        aspectRatio: 1,
      );
      expect(size.width, closeTo(230.4, .001));
    });
  });
}
