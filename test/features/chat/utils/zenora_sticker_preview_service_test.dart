import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:telware_cross_platform/features/chat/view/widget/zenora_sticker_preview_service.dart';

void main() {
  group('ZenoraStickerPreviewService local raster previews', () {
    test('keeps transparent pixels and bounds the first frame to 200px', () {
      final source = img.Image(width: 400, height: 200, numChannels: 4);
      // Use a solid region instead of a single pixel: downsampling averages
      // source samples, so a one-pixel opaque dot should become antialiased.
      for (var y = 40; y < 80; y++) {
        for (var x = 40; x < 80; x++) {
          source.setPixelRgba(x, y, 255, 40, 80, 255);
        }
      }
      final sourceBytes = Uint8List.fromList(img.encodePng(source));

      final previewBytes =
          ZenoraStickerPreviewService.createRasterPreviewBytes(sourceBytes);

      expect(previewBytes, isNotNull);
      final preview = img.decodePng(previewBytes!);
      expect(preview, isNotNull);
      expect(preview!.width, 200);
      expect(preview.height, 100);
      expect(preview.getPixel(0, 0).a.toInt(), 0);
      expect(preview.getPixel(30, 30).a.toInt(), 255);
    });

    test('rejects invalid bytes rather than creating a generic placeholder', () {
      expect(
        ZenoraStickerPreviewService.createRasterPreviewBytes(
          Uint8List.fromList('not an image'.codeUnits),
        ),
        isNull,
      );
    });
  });
}
