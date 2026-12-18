import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

void main() {
  group('GIFContent media metadata', () {
    test('keeps source dimensions and MIME in the local message payload', () {
      final content = GIFContent(
        mediaUrl: 'https://example.test/clip.mp4',
        fileName: 'clip.mp4',
        uploadId: 71,
        mime: 'video/mp4',
        gifWidth: 480,
        gifHeight: 270,
        downloadUrl: 'https://example.test/api/media_download.php?path=clip.mp4',
        storedName: 'clip.mp4',
        sizeBytes: 48000,
        thumbnailUrl: 'https://example.test/uploads/clip-preview.jpg',
        duration: 4,
      );

      expect(content.gifWidth, 480);
      expect(content.gifHeight, 270);
      expect(content.toJson()['gifWidth'], 480);
      expect(content.toJson()['gifHeight'], 270);
      expect(content.toJson()['mime'], 'video/mp4');
      expect(content.downloadUrl, 'https://example.test/api/media_download.php?path=clip.mp4');
      expect(content.storedName, 'clip.mp4');
      expect(content.sizeBytes, 48000);
      expect(content.thumbnailUrl, 'https://example.test/uploads/clip-preview.jpg');
      expect(content.duration, 4);
    });

    test('copyWith preserves dimensions unless replacements are provided', () {
      final content = GIFContent(
        mediaUrl: '/uploads/portrait.gif',
        gifWidth: 270,
        gifHeight: 480,
      );

      final copied = content.copyWith(gifWidth: 360);
      expect(copied.gifWidth, 360);
      expect(copied.gifHeight, 480);
      expect(copied.mediaUrl, '/uploads/portrait.gif');
    });
  });
}
