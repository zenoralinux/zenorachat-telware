import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_preview_effect.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_message_widget.dart';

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
        ZenoraMediaPreviewEffect.saturationMatrixFor(
          ZenoraMediaPreviewKind.videoPoster,
        ),
        hasLength(20),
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

    test('keeps exact 9:16 portrait ratios inside the existing height cap', () {
      final size = ZenoraMediaBubbleLayout.fitAspectRatio(
        preferredWidth: 300,
        maxWidth: 310,
        maxHeight: 390,
        aspectRatio: 9 / 16,
      );

      expect(size.width, closeTo(219.375, 0.001));
      expect(size.height, 390);
      expect(size.width / size.height, closeTo(9 / 16, 0.001));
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

    testWidgets('GIF bubble preserves media ratio without cropping',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                child: GifMessageWidget(
                  url: '',
                  fileName: 'sample.gif',
                  mime: 'image/gif',
                  gifWidth: 400,
                  gifHeight: 200,
                ),
              ),
            ),
          ),
        ),
      );

      final preview = tester.widget<GifMediaPreview>(
        find.byType(GifMediaPreview),
      );
      expect(preview.fit, BoxFit.contain);
      final size = tester.getSize(find.byType(GifMediaPreview));
      expect(size.width / size.height, closeTo(2.0, 0.001));
    });

    testWidgets('removes preview filters after media is ready',
        (WidgetTester tester) async {
      const readyChild = ColoredBox(color: Colors.blue);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ZenoraMediaPreviewEffect(
              kind: ZenoraMediaPreviewKind.photo,
              isBlurred: false,
              child: readyChild,
            ),
          ),
        ),
      );

      expect(find.byWidget(readyChild), findsOneWidget);
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(ColorFiltered), findsNothing);
      expect(find.byType(ClipRect), findsNothing);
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
