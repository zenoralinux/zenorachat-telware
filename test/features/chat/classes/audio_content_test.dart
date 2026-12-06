import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

void main() {
  group('AudioContent', () {
    test('preserves the protected download URL when caching the local file', () {
      final original = AudioContent(
        mediaUrl: '/telegram/uploads/voice.m4a',
        downloadUrl:
            'https://miladalizadw.ir/telegram/api/media_download.php?path=voice.m4a',
        fileName: 'voice.m4a',
        duration: 12,
        isMusic: false,
      );

      final downloaded = original.copyWith(filePath: '/cache/voice.m4a');

      expect(downloaded.filePath, '/cache/voice.m4a');
      expect(
        downloaded.downloadUrl,
        'https://miladalizadw.ir/telegram/api/media_download.php?path=voice.m4a',
      );
      expect(downloaded.mediaUrl, '/telegram/uploads/voice.m4a');
      expect(downloaded.duration, 12);
      expect(downloaded.isMusic, isFalse);
    });

    test('serializes the authenticated download URL separately from media URL', () {
      final content = AudioContent(
        mediaUrl: '/telegram/uploads/voice.m4a',
        downloadUrl:
            'https://miladalizadw.ir/telegram/api/media_download.php?path=voice.m4a',
        fileName: 'voice.m4a',
        duration: 9,
      );

      final json = content.toJson();

      expect(json['audioUrl'], '/telegram/uploads/voice.m4a');
      expect(
        json['downloadUrl'],
        'https://miladalizadw.ir/telegram/api/media_download.php?path=voice.m4a',
      );
    });
  });
}
