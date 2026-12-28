import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

void main() {
  group('ZenoraMusicTrack attachment identity', () {
    ZenoraMusicTrack createTrack(int uploadId) {
      return ZenoraMusicTrack(
        id: 'music-420-$uploadId',
        roomId: '17',
        messageId: '420',
        uploadId: uploadId,
        title: 'Track $uploadId',
        artist: 'Zenora',
        fileName: 'track-$uploadId.mp3',
        downloadUrl: 'https://example.invalid/media-$uploadId',
      );
    }

    test('tracks attached to one message keep separate cache identities', () {
      final first = createTrack(101);
      final second = createTrack(102);

      expect(first.messageId, second.messageId);
      expect(first.cacheKey, isNot(second.cacheKey));
      expect(first.id, isNot(second.id));
    });

    test('copyWith preserves the upload identity', () {
      final original = createTrack(101);
      final copied = original.copyWith(filePath: '/tmp/track.mp3');

      expect(copied.uploadId, 101);
      expect(copied.cacheKey, original.cacheKey);
      expect(copied.filePath, '/tmp/track.mp3');
    });

    test('legacy single-upload messages retain their stable cache key', () {
      final track = createTrack(0);

      expect(track.cacheKey, 'music-17-420');
    });
  });
}
