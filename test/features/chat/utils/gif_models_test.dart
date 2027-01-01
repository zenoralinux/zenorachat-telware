import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';

void main() {
  group('Zenora GIF model parsing', () {
    test('parses saved GIF uploads from the account library contract', () {
      final gif = GifItem.fromSavedMap({
        'upload_id': 42,
        'url': '/uploads/tenor-cat.mp4',
        'name': 'Tenor-cat.mp4',
        'mime': 'video/mp4',
        'size_bytes': 12345,
        'stored_name': 'tenor-cat.mp4',
        'thumbnail_url': '/uploads/thumbnails/tenor-cat.jpg',
        'download_url': 'https://example.test/api/media_download.php?path=tenor-cat.mp4',
        'width': 480,
        'height': 270,
      });

      expect(gif.uploadId, 42);
      expect(gif.url, '/uploads/tenor-cat.mp4');
      expect(gif.name, 'Tenor-cat.mp4');
      expect(gif.mime, 'video/mp4');
      expect(gif.isVideo, isTrue);
      expect(gif.storedName, 'tenor-cat.mp4');
      expect(gif.previewUrl, '/uploads/thumbnails/tenor-cat.jpg');
      expect(gif.downloadUrl, 'https://example.test/api/media_download.php?path=tenor-cat.mp4');
      expect(gif.width, 480);
      expect(gif.height, 270);
    });

    test('parses Tenor search results and preserves pagination identity', () {
      final gif = GifItem.fromSearchMap({
        'id': 'tenor_123',
        'title': 'Funny cat',
        'gif_url': 'https://media.tenor.com/cat.gif',
        'preview_url': 'https://media.tenor.com/cat-preview.gif',
        'mime': 'image/gif',
        'width': 320,
        'height': 240,
      });

      expect(gif.tenorId, 'tenor_123');
      expect(gif.title, 'Funny cat');
      expect(gif.previewUrl, 'https://media.tenor.com/cat-preview.gif');
      expect(gif.width, 320);
      expect(gif.height, 240);
      expect(gif.isVideo, isFalse);
    });

    test('copyWith keeps locally cached GIF aspect metadata', () {
    const gif = GifItem(
      uploadId: 7,
      url: '/uploads/portrait.mp4',
      width: 0,
      height: 0,
    );
    final hydrated = gif.copyWith(width: 360, height: 640, sizeBytes: 120000);

    expect(hydrated.width, 360);
    expect(hydrated.height, 640);
    expect(hydrated.sizeBytes, 120000);
    expect(hydrated.url, gif.url);
  });

  test('recognizes imported Tenor MP4 records as playable video GIFs', () {
      final gif = GifItem.fromImportedMap({
        'upload_id': '99',
        'tenor_id': 'tenor_99',
        'url': '/uploads/tenor-99.mp4',
        'name': 'Tenor-99.mp4',
        'mime': 'video/mp4',
      });

      expect(gif.uploadId, 99);
      expect(gif.isVideo, isTrue);
    });
  });
}
