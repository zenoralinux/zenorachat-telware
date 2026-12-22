import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_upload_file_name.dart';

void main() {
  group('normalizeZenoraUploadFileName', () {
    test('preserves the original display filename', () {
      expect(
        normalizeZenoraUploadFileName('My Photo (1).JPG', 'temporary_123.jpg'),
        'My Photo (1).JPG',
      );
    });

    test('preserves Unicode filenames', () {
      expect(
        normalizeZenoraUploadFileName('تصویر نهایی.png', 'temporary.png'),
        'تصویر نهایی.png',
      );
    });

    test('uses only the final path segment', () {
      expect(
        normalizeZenoraUploadFileName(r'C:\\Pictures\\photo.jpg', 'fallback.jpg'),
        'photo.jpg',
      );
      expect(
        normalizeZenoraUploadFileName('../photo.jpg', 'fallback.jpg'),
        'photo.jpg',
      );
    });

    test('falls back for empty or invalid names', () {
      expect(normalizeZenoraUploadFileName('  ', 'temporary.bin'), 'temporary.bin');
      expect(normalizeZenoraUploadFileName('../', 'temporary.bin'), 'temporary.bin');
      expect(normalizeZenoraUploadFileName(null, ''), 'attachment.bin');
    });

    test('replaces control characters without damaging normal text', () {
      expect(
        normalizeZenoraUploadFileName('photo\nfinal.jpg', 'fallback.jpg'),
        'photo_final.jpg',
      );
    });
  });
}
