import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';

void main() {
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
