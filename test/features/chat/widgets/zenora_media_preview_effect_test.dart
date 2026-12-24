import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_preview_effect.dart';

void main() {
  group('Zenora media preview Web parity', () {
    test('uses the Web blur, saturation and scale values', () {
      expect(
        ZenoraMediaPreviewEffect.blurSigmaFor(ZenoraMediaPreviewKind.photo),
        14.0,
      );
      expect(
        ZenoraMediaPreviewEffect.blurSigmaFor(ZenoraMediaPreviewKind.gifPoster),
        14.0,
      );
      expect(
        ZenoraMediaPreviewEffect.blurSigmaFor(ZenoraMediaPreviewKind.videoPoster),
        1.4,
      );
      expect(
        ZenoraMediaPreviewEffect.saturationFor(
          ZenoraMediaPreviewKind.videoPoster,
        ),
        0.86,
      );
      expect(
        ZenoraMediaPreviewEffect.blurSigmaFor(
          ZenoraMediaPreviewKind.albumPhoto,
        ),
        1.2,
      );
      expect(
        ZenoraMediaPreviewEffect.saturationFor(
          ZenoraMediaPreviewKind.albumPhoto,
        ),
        0.85,
      );
      expect(
        ZenoraMediaPreviewEffect.scaleFor(ZenoraMediaPreviewKind.photo),
        1.08,
      );
    });

    test('keeps the existing width ceiling and preserves portrait ratio', () {
      final size = ZenoraMediaBubbleLayout.fitAspectRatio(
        preferredWidth: 300,
        maxWidth: 310,
        maxHeight: 390,
        aspectRatio: 0.5,
      );

      expect(size.width, 195);
      expect(size.height, 390);
      expect(size.width / size.height, 0.5);
    });

    test('does not alter the preferred width for landscape media', () {
      final size = ZenoraMediaBubbleLayout.fitAspectRatio(
        preferredWidth: 300,
        maxWidth: 310,
        maxHeight: 390,
        aspectRatio: 16 / 9,
      );

      expect(size.width, 300);
      expect(size.height, closeTo(168.75, 0.001));
      expect(size.width / size.height, closeTo(16 / 9, 0.001));
    });

    testWidgets('removes all preview filters after media is ready',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ZenoraMediaPreviewEffect(
              kind: ZenoraMediaPreviewKind.photo,
              isBlurred: false,
              child: ColoredBox(color: Colors.blue),
            ),
          ),
        ),
      );

      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(ColorFiltered), findsNothing);
      expect(find.byType(Transform), findsNothing);
    });

    testWidgets('blurs only the preview child while exposing a clip boundary',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ZenoraMediaPreviewEffect(
              kind: ZenoraMediaPreviewKind.videoPoster,
              child: ColoredBox(color: Colors.blue),
            ),
          ),
        ),
      );

      expect(find.byType(ImageFiltered), findsOneWidget);
      expect(find.byType(ColorFiltered), findsOneWidget);
      expect(find.byType(ClipRect), findsOneWidget);
    });
  });
}
