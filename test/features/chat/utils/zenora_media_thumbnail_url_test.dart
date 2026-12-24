import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_thumbnail_url.dart';

void main() {
  test('skips null and blank preview values and uses a valid legacy thumbnail', () {
    expect(
      zenoraFirstNonEmptyMediaUrl(<dynamic>[
        null,
        '',
        '   ',
        'https://example.test/legacy-thumbnail.jpg',
      ]),
      'https://example.test/legacy-thumbnail.jpg',
    );
  });

  test('prefers the new preview when it is actually populated', () {
    expect(
      zenoraFirstNonEmptyMediaUrl(<dynamic>[
        'https://example.test/preview.jpg',
        'https://example.test/legacy-thumbnail.jpg',
      ]),
      'https://example.test/preview.jpg',
    );
  });

  test('trims URLs and avoids duplicate candidates', () {
    expect(
      zenoraFirstNonEmptyMediaUrl(<dynamic>[
        '  https://example.test/preview.jpg ',
        'https://example.test/preview.jpg',
      ]),
      'https://example.test/preview.jpg',
    );
  });

  test('returns an empty string when no usable URL exists', () {
    expect(zenoraFirstNonEmptyMediaUrl(<dynamic>[null, '', '  ']), isEmpty);
  });
}
