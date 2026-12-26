import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';

void main() {
  group('stickerPreviewUrlFromMediaUrl', () {
    test('creates an alpha poster URL for public WebM sticker media', () {
      expect(
        stickerPreviewUrlFromMediaUrl(
          'https://cdn.example.test/uploads/stickers/animals/cat.webm',
        ),
        'https://cdn.example.test/uploads/stickers/animals/cat.webm.preview.webp',
      );
    });

    test('preserves query parameters and fragments on signed sticker URLs', () {
      expect(
        stickerPreviewUrlFromMediaUrl(
          'https://cdn.example.test/uploads/stickers/animals/cat.webm?token=abc&expires=123#poster',
        ),
        'https://cdn.example.test/uploads/stickers/animals/cat.webm.preview.webp?token=abc&expires=123#poster',
      );
    });

    test('does not guess poster endpoints for non-sticker media', () {
      expect(
        stickerPreviewUrlFromMediaUrl(
          'https://cdn.example.test/uploads/videos/cat.webm',
        ),
        isEmpty,
      );
    });
  });
}