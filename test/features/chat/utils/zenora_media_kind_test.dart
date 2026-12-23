import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';

void main() {
  group('normalizeZenoraMediaKind', () {
    test('semantic music kind wins over generic metadata', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'music',
        'mime': 'application/octet-stream',
        'original_name': 'track.bin',
      }), 'music');
    });

    test('semantic voice kind is never promoted to music', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'voice',
        'mime': 'audio/mpeg',
        'original_name': 'recording.mp3',
      }), 'voice');
    });

    test('legacy document with audio MIME is classified as music', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'mime': 'audio/mpeg',
        'original_name': 'song.mp3',
        'stored_name': 'music/song.mp3',
        'upload_id': 12,
      }), 'music');
    });

    test('legacy document with audio extension is classified as music', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'mime': 'application/octet-stream',
        'original_name': 'album-track.flac',
        'upload_id': '13',
      }), 'music');
    });

    test('application/ogg uploads are recognized as music', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'file',
        'mime': 'application/ogg',
        'original_name': 'track.ogg',
      }), 'music');
    });

    test('legacy voice filename remains a voice message', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'mime': 'audio/webm',
        'original_name': 'voice_173351_recording.webm',
        'upload_id': 14,
      }), 'voice');
    });

    test('generic audio kind is treated as music', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'audio',
        'mime': 'audio/mp4',
        'original_name': 'track.m4a',
      }), 'music');
    });

    test('explicit document remains a document for image MIME', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'upload_media_kind': 'document',
        'mime': 'image/jpeg',
        'original_name': 'photo.jpg',
        'upload_id': 15,
      }), 'document');
    });

    test('explicit document remains a document for video MIME', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'upload_media_kind': 'document',
        'mime': 'video/mp4',
        'original_name': 'clip.mp4',
        'upload_id': 16,
      }), 'document');
    });

    test('explicit document wins over stale photo/video upload metadata', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'upload_media_kind': 'photo',
        'mime': 'image/jpeg',
        'upload_id': 17,
      }), 'document');
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'upload_media_kind': 'video',
        'mime': 'video/mp4',
        'upload_id': 18,
      }), 'document');
    });

    test('upload row document kind wins over API image inference', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'photo',
        'upload_media_kind': 'document',
        'mime': 'image/jpeg',
        'original_name': 'photo.jpg',
        'created_at': '2026-12-20 12:30:00',
        'upload_id': 19,
      }), 'document');
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'photo',
        'upload_media_kind': 'document',
        'mime': 'image/png',
        'original_name': 'image.png',
        'upload_id': 20,
      }), 'document');
    });

    test('upload row document kind wins over inferred video and audio kinds', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'video',
        'upload_media_kind': 'document',
        'mime': 'video/mp4',
        'original_name': 'clip.mp4',
        'upload_id': 21,
      }), 'document');
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'music',
        'upload_media_kind': 'document',
        'mime': 'audio/mpeg',
        'original_name': 'track.mp3',
        'upload_id': 22,
      }), 'document');
    });

    test('legacy document audio uploaded before Send as File is restored as music', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'upload_media_kind': 'document',
        'mime': 'audio/mpeg',
        'original_name': 'old-track.mp3',
        'created_at': '2026-12-20 12:30:00',
        'upload_id': 23,
      }), 'music');
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'upload_media_kind': 'document',
        'mime': 'application/octet-stream',
        'original_name': 'old-album.flac',
        'created_at': '2026-12-20 08:15:00',
        'upload_id': 24,
      }), 'music');
    });

    test('recent explicit Send as File audio remains a document', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'music',
        'upload_media_kind': 'document',
        'mime': 'audio/mpeg',
        'original_name': 'sent-as-file.mp3',
        'created_at': '2026-12-23 09:00:00',
        'upload_id': 25,
      }), 'document');
    });

    test('document audio without a timestamp is kept conservative', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'music',
        'upload_media_kind': 'document',
        'mime': 'audio/mpeg',
        'original_name': 'unknown-age.mp3',
        'upload_id': 26,
      }), 'document');
    });

    test('stored music and voice kinds remain semantic media', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'music',
        'upload_media_kind': 'music',
        'mime': 'audio/mpeg',
        'original_name': 'track.mp3',
      }), 'music');
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'voice',
        'upload_media_kind': 'voice',
        'mime': 'audio/mp4',
        'original_name': 'recording.m4a',
      }), 'voice');
    });

    test('ordinary PDF documents remain documents', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'document',
        'mime': 'application/pdf',
        'original_name': 'notes.pdf',
      }), 'document');
    });

    test('explicit image and video kinds are preserved', () {
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'photo',
        'mime': 'application/octet-stream',
        'original_name': 'image.bin',
      }), 'photo');
      expect(normalizeZenoraMediaKind(<String, dynamic>{
        'media_kind': 'video',
        'mime': 'video/mp4',
        'original_name': 'clip.mp4',
      }), 'video');
    });
  });

  group('normalizeZenoraMediaItemKind', () {
    test('preserves explicit video kind', () {
      expect(normalizeZenoraMediaItemKind(<String, dynamic>{
        'media_kind': 'video',
        'mime': 'video/mp4',
      }), 'video');
    });

    test('recognizes image attachments in a mixed album', () {
      expect(normalizeZenoraMediaItemKind(<String, dynamic>{
        'media_kind': '',
        'mime': 'image/jpeg',
      }), 'photo');
    });

    test('recognizes animated GIF separately', () {
      expect(normalizeZenoraMediaItemKind(<String, dynamic>{
        'mime': 'image/gif',
      }), 'gif');
    });

    test('normalizes MIME parameters when kind is absent', () {
      expect(normalizeZenoraMediaItemKind(<String, dynamic>{
        'mime': 'video/webm; codecs=vp9',
      }), 'video');
    });
  });
}
