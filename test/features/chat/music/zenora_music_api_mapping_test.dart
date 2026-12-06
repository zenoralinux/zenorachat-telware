import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

void main() {
  setUpAll(() {
    dotenv.testLoad(
      fileInput: '''
ZENORA_WEB_URL=https://miladalizadw.ir/telegram/
ZENORA_API_URL=https://miladalizadw.ir/telegram/api/
''',
    );
  });

  group('Zenora music_list.php API mapping', () {
    test('maps the web API response into a playable room track', () {
      final client = ZenoraApiClient.instance;
      final track = ZenoraMusicTrack.fromApi(
        <String, dynamic>{
          'id': 'music-512',
          'message_id': 512,
          // Some older API deployments may omit room_id on a track row.
          'title': 'Night Drive',
          'artist': 'Zenora Artist',
          'album': 'After Hours',
          'file_name': 'night-drive.mp3',
          'mime': 'audio/mpeg',
          'size_bytes': 4096,
          'duration': 186,
          'file_url': '/telegram/uploads/music/night-drive.mp3',
          'artwork_url': '',
          'artwork_thumbnail_url': '/telegram/uploads/artwork/night-drive.jpg',
          'stored_name': 'music/night-drive.mp3',
        },
        client,
        fallbackRoomId: '37',
      );

      expect(track.id, 'music-512');
      expect(track.messageId, '512');
      expect(track.roomId, '37');
      expect(track.title, 'Night Drive');
      expect(track.artist, 'Zenora Artist');
      expect(track.album, 'After Hours');
      expect(track.durationSeconds, 186);
      expect(
        track.downloadUrl,
        contains('/telegram/api/media_download.php?path=music%2Fnight-drive.mp3'),
      );
      expect(
        track.artworkUrl,
        'https://miladalizadw.ir/telegram/uploads/artwork/night-drive.jpg',
      );
    });

    test('prefers the explicit room and download URLs when supplied', () {
      final client = ZenoraApiClient.instance;
      final track = ZenoraMusicTrack.fromApi(
        <String, dynamic>{
          'id': 'music-900',
          'message_id': 900,
          'room_id': 37,
          'title': 'Explicit URL',
          'file_name': 'explicit.mp3',
          'file_url': '/telegram/uploads/music/explicit.mp3',
          'download_url':
              'https://miladalizadw.ir/telegram/api/media_download.php?path=music%2Fexplicit.mp3',
        },
        client,
        fallbackRoomId: '99',
      );

      expect(track.roomId, '37');
      expect(
        track.downloadUrl,
        'https://miladalizadw.ir/telegram/api/media_download.php?path=music%2Fexplicit.mp3',
      );
    });
  });
}
