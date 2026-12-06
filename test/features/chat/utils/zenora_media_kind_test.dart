import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';

void main() {
  group('normalizeZenoraMediaKind', () {
    test('keeps an explicit Video Note distinct from ordinary video', () {
      expect(normalizeZenoraMediaKind({
        'media_kind': 'video_note', 'mime': 'video/webm',
        'original_name': 'capture.webm',
      }), 'video_note');
      expect(normalizeZenoraMediaKind({
        'media_kind': 'video', 'mime': 'video/mp4',
        'original_name': 'capture.mp4',
      }), 'video');
    });

    test('does not convert WebM video into GIF or sticker by MIME alone', () {
      expect(normalizeZenoraMediaKind({
        'media_kind': '', 'mime': 'video/webm',
        'original_name': 'clip.webm', 'stored_name': 'a1b2c3.webm',
      }), 'video');
    });

    test('recognizes a multi-attachment photo message as one album', () {
      expect(normalizeZenoraMediaKind({
        'media_kind': '',
        'mime': 'image/jpeg',
        'media_items': [
          {'upload_id': 10, 'mime': 'image/jpeg'},
          {'upload_id': 11, 'mime': 'image/png'},
        ],
      }), 'album');
    });

    test('preserves explicit album kind and does not infer one from a single attachment', () {
      expect(normalizeZenoraMediaKind({
        'media_kind': 'album',
        'mime': 'image/jpeg',
        'media_items': [
          {'upload_id': 10, 'mime': 'image/jpeg'},
        ],
      }), 'album');
      expect(normalizeZenoraMediaKind({
        'media_kind': 'photo',
        'mime': 'image/jpeg',
        'media_items': [
          {'upload_id': 10, 'mime': 'image/jpeg'},
        ],
      }), 'photo');
    });

    test('keeps animated WebM stickers separate from videos', () {
      expect(normalizeZenoraMediaKind({
        'media_kind': 'sticker', 'mime': 'video/webm',
        'original_name': 'animated-sticker.webm',
      }), 'sticker');
      expect(normalizeZenoraMediaKind({
        'media_kind': '', 'mime': 'video/webm',
        'stored_name': 'stickers/pack/animated.webp',
      }), 'sticker');
    });

    test('keeps GIF payloads separate even when stored as video', () {
      expect(normalizeZenoraMediaKind({
        'media_kind': 'gif', 'mime': 'video/mp4',
        'original_name': 'animation.mp4',
      }), 'gif');
      expect(normalizeZenoraMediaKind({
        'media_kind': '', 'mime': 'video/webm', 'body': ':gif:caption',
      }), 'gif');
      expect(normalizeZenoraMediaKind({
        'media_kind': '', 'mime': 'image/gif',
      }), 'gif');
    });

    test('explicit API kind wins over conflicting legacy markers', () {
      expect(normalizeZenoraMediaKind({
        'media_kind': 'video', 'body': ':gif:',
        'stored_name': 'stickers/legacy.webm',
      }), 'video');
    });

    test('recognizes legacy Video Note thumbnail and filename markers', () {
      expect(normalizeZenoraMediaKind({
        'media_kind': '', 'mime': 'video/mp4',
        'thumbnail_stored_name': 'thumbnails/video_note_abc.jpg',
      }), 'video_note');
      expect(normalizeZenoraMediaKind({
        'media_kind': '', 'mime': 'video/mp4',
        'original_name': 'video-note-legacy.mp4',
      }), 'video_note');
    });
  });
}
