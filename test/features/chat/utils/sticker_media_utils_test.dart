import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';

void main() {
  group('detectStickerExtension', () {
    test('recognizes WebM/Matroska EBML payloads', () {
      final bytes = Uint8List.fromList([
        0x1a, 0x45, 0xdf, 0xa3, ...'webm'.codeUnits,
      ]);

      expect(detectStickerExtension(bytes), 'webm');
    });

    test('recognizes gzip-compressed TGS payloads', () {
      expect(
        detectStickerExtension(Uint8List.fromList([0x1f, 0x8b, 0x08, 0x00])),
        'tgs',
      );
    });

    test('recognizes WebP payloads', () {
      final bytes = Uint8List.fromList([
        ...'RIFF'.codeUnits,
        0x00, 0x00, 0x00, 0x00,
        ...'WEBP'.codeUnits,
      ]);

      expect(detectStickerExtension(bytes), 'webp');
    });

    test('recognizes both GIF signatures', () {
      expect(
        detectStickerExtension(Uint8List.fromList('GIF87a'.codeUnits)),
        'gif',
      );
      expect(
        detectStickerExtension(Uint8List.fromList('GIF89a'.codeUnits)),
        'gif',
      );
    });

    test('recognizes PNG and JPEG payloads', () {
      expect(
        detectStickerExtension(Uint8List.fromList([
          0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
        ])),
        'png',
      );
      expect(
        detectStickerExtension(Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9])),
        'jpg',
      );
    });

    test('recognizes raw Lottie JSON', () {
      const json = '{"v":"5.7.4","layers":[]}';
      expect(
        detectStickerExtension(Uint8List.fromList(json.codeUnits)),
        'json',
      );
    });

    test('rejects empty and non-media payloads', () {
      expect(detectStickerExtension(Uint8List(0)), isNull);
      expect(
        detectStickerExtension(Uint8List.fromList('<html>error</html>'.codeUnits)),
        isNull,
      );
    });
  });

  group('stickerExtensionFromPath', () {
    test('matches extensions without case sensitivity', () {
      expect(stickerExtensionFromPath('/cache/STICKER.WEBM'), 'webm');
      expect(stickerExtensionFromPath('/cache/sticker.TGS'), 'tgs');
    });

    test('returns null for paths without a supported extension', () {
      expect(stickerExtensionFromPath('/cache/sticker.bin'), isNull);
      expect(stickerExtensionFromPath(null), isNull);
    });
  });

  group('stickerPreviewUrlFromMediaUrl', () {
  test('maps public WebP stickers to the sidecar preview', () {
    expect(
      stickerPreviewUrlFromMediaUrl(
        'https://example.test/telegram/uploads/stickers/animals/cat.webp',
      ),
      'https://example.test/telegram/uploads/stickers/animals/cat.webp.preview.webp',
    );
  });

  test('maps public WebM stickers to the sidecar preview', () {
    expect(
      stickerPreviewUrlFromMediaUrl(
        'https://example.test/uploads/stickers/animals/cat.webm?old=1',
      ),
      'https://example.test/uploads/stickers/animals/cat.webm.preview.webp?old=1',
    );
  });

  test('does not guess protected-media or unrelated paths', () {
    expect(
      stickerPreviewUrlFromMediaUrl(
        'https://example.test/telegram/api/media_download.php?id=42',
      ),
      isEmpty,
    );
    expect(
      stickerPreviewUrlFromMediaUrl(
        'https://example.test/uploads/photos/cat.webp',
      ),
      isEmpty,
    );
  });
});
}
