import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_cached_media_preview.dart';

void main() {
  group('ZenoraMediaPreviewCache', () {
    test('uses the same cache filename across app launches', () {
      final first = ZenoraMediaPreviewCache.cacheFileNameFor(
        url: 'https://miladalizadw.ir/telegram/uploads/thumbnails/preview_a.webp',
        cacheKey: 'room-8-message-41-video-poster',
      );
      final second = ZenoraMediaPreviewCache.cacheFileNameFor(
        url: 'https://miladalizadw.ir/telegram/uploads/thumbnails/preview_a.webp',
        cacheKey: 'room-8-message-41-video-poster',
      );
      expect(first, second);
      expect(first, endsWith('.webp'));
    });

    test('isolates preview variants and changed derivative URLs', () {
      final photo = ZenoraMediaPreviewCache.cacheFileNameFor(
        url: 'https://miladalizadw.ir/telegram/uploads/thumbnails/photo.webp',
        cacheKey: 'message-41-photo-preview',
      );
      final poster = ZenoraMediaPreviewCache.cacheFileNameFor(
        url: 'https://miladalizadw.ir/telegram/uploads/thumbnails/photo.webp',
        cacheKey: 'message-41-video-poster',
      );
      final refreshed = ZenoraMediaPreviewCache.cacheFileNameFor(
        url: 'https://miladalizadw.ir/telegram/uploads/thumbnails/photo-v2.webp',
        cacheKey: 'message-41-photo-preview',
      );
      expect(photo, isNot(poster));
      expect(photo, isNot(refreshed));
    });
  });
}
