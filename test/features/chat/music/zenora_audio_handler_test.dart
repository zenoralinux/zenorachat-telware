import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:telware_cross_platform/features/chat/services/zenora_audio_handler.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

void main() {
  group('Zenora MediaSession metadata', () {
    test('maps track identity and audio tags into a system MediaItem', () {
      const track = ZenoraMusicTrack(
        id: 'music-512',
        roomId: '37',
        messageId: '512',
        uploadId: 9001,
        title: 'Night Drive',
        artist: 'Zenora Artist',
        album: 'After Hours',
        fileName: 'night-drive.mp3',
        downloadUrl: 'https://miladalizadw.ir/telegram/api/media_download.php?path=music%2Fnight-drive.mp3',
        artworkUrl: 'https://miladalizadw.ir/telegram/uploads/artwork/night-drive.jpg',
        mime: 'audio/mpeg',
        sizeBytes: 4096,
        durationSeconds: 186,
      );
      final item = ZenoraAudioHandler.mediaItemForTrack(track);
      expect(item.id, track.cacheKey);
      expect(item.title, 'Night Drive');
      expect(item.artist, 'Zenora Artist');
      expect(item.album, 'After Hours');
      expect(item.duration, const Duration(seconds: 186));
      expect(item.extras?['room_id'], '37');
      expect(item.extras?['message_id'], '512');
      expect(item.extras?['upload_id'], 9001);
      expect(item.artUri, Uri.parse(track.artworkUrl));
    });

    test('uses the player duration when it is more accurate than API metadata', () {
      const track = ZenoraMusicTrack(
        id: 'music-513',
        roomId: '37',
        messageId: '513',
        title: 'Untitled',
        artist: '',
        album: '',
        fileName: 'music.mp3',
        downloadUrl: 'https://miladalizadw.ir/telegram/api/media_download.php?path=music%2Ftrack.mp3',
      );
      final item = ZenoraAudioHandler.mediaItemForTrack(
        track,
        duration: const Duration(minutes: 4, seconds: 12),
      );
      expect(item.duration, const Duration(minutes: 4, seconds: 12));
      expect(item.title, 'Untitled');
      expect(item.artist, isNull);
      expect(item.album, isNull);
    });
  });

  group('Zenora MediaSession state mapping', () {
    test('maps every just_audio processing state to audio_service', () {
      expect(ZenoraAudioHandler.toAudioProcessingState(ja.ProcessingState.idle),
          AudioProcessingState.idle);
      expect(ZenoraAudioHandler.toAudioProcessingState(ja.ProcessingState.loading),
          AudioProcessingState.loading);
      expect(ZenoraAudioHandler.toAudioProcessingState(ja.ProcessingState.buffering),
          AudioProcessingState.buffering);
      expect(ZenoraAudioHandler.toAudioProcessingState(ja.ProcessingState.ready),
          AudioProcessingState.ready);
      expect(ZenoraAudioHandler.toAudioProcessingState(ja.ProcessingState.completed),
          AudioProcessingState.completed);
    });
  });
}
