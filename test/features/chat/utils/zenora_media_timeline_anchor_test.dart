import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_timeline_anchor.dart';

void main() {
  group('findZenoraMediaTimelineAnchorIndex', () {
    final items = <Map<String, dynamic>>[
      <String, dynamic>{'message_id': 40, 'upload_id': 700},
      <String, dynamic>{'message_id': 41, 'upload_id': 701},
      <String, dynamic>{'message_id': '41', 'upload_id': '702'},
      <String, dynamic>{'message_id': 42, 'upload_id': 700},
    ];

    test('matches the exact message and upload pair', () {
      expect(
        findZenoraMediaTimelineAnchorIndex(
          items: items,
          messageId: 41,
          uploadId: 702,
        ),
        2,
      );
    });

    test('does not match an upload ID belonging to another message', () {
      expect(
        findZenoraMediaTimelineAnchorIndex(
          items: items,
          messageId: 43,
          uploadId: 700,
        ),
        -1,
      );
    });

    test('returns -1 for invalid identity values', () {
      expect(
        findZenoraMediaTimelineAnchorIndex(
          items: items,
          messageId: 0,
          uploadId: 700,
        ),
        -1,
      );
      expect(
        findZenoraMediaTimelineAnchorIndex(
          items: items,
          messageId: 41,
          uploadId: 0,
        ),
        -1,
      );
    });
  });
}
