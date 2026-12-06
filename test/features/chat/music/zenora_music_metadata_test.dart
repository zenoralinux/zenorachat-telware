import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

void main() {
  group('AudioContent music metadata', () {
    test('retains Zenora music metadata in the model and JSON representation', () {
      final content = AudioContent(
        mediaUrl: 'https://miladalizadw.ir/telegram/uploads/music/song.mp3',
        downloadUrl:
            'https://miladalizadw.ir/telegram/api/media_download.php?path=music/song.mp3',
        fileName: 'song.mp3',
        duration: 214,
        isMusic: true,
        title: 'Song Title',
        artist: 'Artist Name',
        album: 'Album Name',
        artworkUrl: 'https://miladalizadw.ir/telegram/uploads/art/song.jpg',
        mime: 'audio/mpeg',
        sizeBytes: 8400000,
        uploadId: 125,
        storedName: 'music/song.mp3',
      );

      expect(content.getContent(), 'Song Title');
      expect(content.toJson()['title'], 'Song Title');
      expect(content.toJson()['artist'], 'Artist Name');
      expect(content.toJson()['album'], 'Album Name');
      expect(content.toJson()['artworkUrl'],
          'https://miladalizadw.ir/telegram/uploads/art/song.jpg');
      expect(content.toJson()['storedName'], 'music/song.mp3');
    });

    test('copyWith keeps metadata when only the downloaded path changes', () {
      final content = AudioContent(
        fileName: 'song.mp3',
        isMusic: true,
        title: 'Song Title',
        artist: 'Artist Name',
        album: 'Album Name',
        mime: 'audio/mpeg',
        sizeBytes: 1024,
      );

      final downloaded = content.copyWith(filePath: '/cache/song.mp3');

      expect(downloaded.filePath, '/cache/song.mp3');
      expect(downloaded.title, 'Song Title');
      expect(downloaded.artist, 'Artist Name');
      expect(downloaded.album, 'Album Name');
      expect(downloaded.isMusic, isTrue);
    });
  });
}
