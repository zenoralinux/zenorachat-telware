import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_data_usage_service.dart';

void main() {
  test('network accounting does not initialize Hive-backed auto-download settings', () async {
    // HTTP interceptors also run during authentication, before the app has
    // opened Hive boxes. Metrics must never initialize the download engine.
    await ZenoraDataUsageService.instance.recordBytes(
      direction: 'sent',
      category: 'messages',
      bytes: 42,
    );
  });

  group('ZenoraDataUsageSnapshot', () {
    test('aggregates sent and received bytes by network and media type', () {
      final snapshot = ZenoraDataUsageSnapshot.fromMap(<String, dynamic>{
        'sent': <String, dynamic>{
          'wifi': <String, int>{'photos': 120, 'messages': 30},
          'mobile': <String, int>{'videos': 80},
        },
        'received': <String, dynamic>{
          'wifi': <String, int>{'photos': 400},
          'roaming': <String, int>{'voice': 50},
        },
      });

      expect(snapshot.sentFor('wifi')['photos'], 120);
      expect(snapshot.receivedFor('wifi')['photos'], 400);
      expect(snapshot.sentFor('all')['videos'], 80);
      expect(snapshot.receivedFor('all')['voice'], 50);
      expect(snapshot.totalSent, 230);
      expect(snapshot.totalReceived, 450);
      expect(snapshot.totalBytes, 680);
    });

    test('missing or malformed usage values default safely to zero', () {
      final snapshot = ZenoraDataUsageSnapshot.fromMap(<String, dynamic>{
        'sent': <String, dynamic>{
          'wifi': <String, dynamic>{'photos': -5, 'videos': 'unknown'},
        },
      });

      expect(snapshot.sentFor('wifi')['photos'], 0);
      expect(snapshot.sentFor('wifi')['videos'], 0);
      expect(snapshot.totalReceived, 0);
    });

    test('formats byte values without fabricated nonzero defaults', () {
      expect(ZenoraDataUsageService.formatBytes(0), '0 B');
      expect(ZenoraDataUsageService.formatBytes(1024), '1.0 KB');
      expect(ZenoraDataUsageService.formatBytes(1024 * 1024), '1.0 MB');
    });
  });

  group('Upload media type mapping', () {
    test('maps chunk registry media kinds to usage categories', () {
      expect(ZenoraDataUsageService.categoryForMediaKind('photo'), 'photos');
      expect(ZenoraDataUsageService.categoryForMediaKind('video_note'), 'videos');
      expect(ZenoraDataUsageService.categoryForMediaKind('voice'), 'voice');
      expect(ZenoraDataUsageService.categoryForMediaKind('music'), 'music');
      expect(ZenoraDataUsageService.categoryForMediaKind('gif'), 'gifs');
      expect(ZenoraDataUsageService.categoryForMediaKind('document'), 'files');
      expect(ZenoraDataUsageService.categoryForMediaKind('sticker'), 'stickers');
      expect(ZenoraDataUsageService.categoryForMediaKind('unknown'), isEmpty);
    });
  });

  group('Zenora cache classification', () {
    test('categorizes known durable cache filename patterns', () {
      expect(
        ZenoraDataUsageService.categoryForCachePath('/documents/zenora-voice-cache/voice-room-1.m4a'),
        'voice',
      );
      expect(
        ZenoraDataUsageService.categoryForCachePath('/support/zenora-video-notes/video_note_abc.mp4'),
        'videos',
      );
      expect(
        ZenoraDataUsageService.categoryForCachePath('/support/zenora-stickers/sticker_abc.webp'),
        'stickers',
      );
      expect(
        ZenoraDataUsageService.categoryForCachePath('/support/zenora-media-previews/gif-preview.webp'),
        'gifs',
      );
    });

    test('classifies media download requests from stable media keys', () {
      expect(
        ZenoraDataUsageService.categoryForMedia(cacheKey: 'voice-5-13', fileName: 'voice.m4a'),
        'voice',
      );
      expect(
        ZenoraDataUsageService.categoryForMedia(cacheKey: 'video-note:5:13', fileName: 'note.mp4'),
        'videos',
      );
      expect(
        ZenoraDataUsageService.categoryForMedia(cacheKey: 'gif-91', fileName: 'loop.mp4'),
        'gifs',
      );
      expect(
        ZenoraDataUsageService.categoryForMedia(cacheKey: 'document_5:15', fileName: 'file.pdf'),
        'files',
      );
    });
  });
}
