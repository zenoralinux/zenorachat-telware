import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_shared_content_tab.dart';

void main() {
  group('profile Voice row presentation', () {
    test('uses the sender display name instead of the original filename', () {
      expect(
        zenoraProfileVoiceSenderTitle(<String, dynamic>{
          'sender_display_name': 'Alex Johnson',
          'sender_username': 'private-login',
          'original_name': 'voice-182.m4a',
        }),
        'Alex Johnson',
      );
    });

    test('does not expose a private username when display name is absent', () {
      expect(
        zenoraProfileVoiceSenderTitle(<String, dynamic>{
          'sender_display_name': '',
          'sender_username': '',
          'original_name': 'voice-182.m4a',
        }),
        'Unknown sender',
      );
    });

    test('voice subtitle omits the repeated Voice message label', () {
      final subtitle = zenoraProfileVoiceSubtitle(
        isVideoNote: false,
        size: '420 KB',
        duration: '00:18',
        date: '28 Dec',
      );

      expect(subtitle, '420 KB · 00:18 · 28 Dec');
      expect(subtitle, isNot(contains('Voice message')));
    });

    test('video notes retain their distinct media label', () {
      expect(
        zenoraProfileVoiceSubtitle(
          isVideoNote: true,
          size: '1.2 MB',
          duration: '00:07',
          date: '28 Dec',
        ),
        'Video message · 1.2 MB · 00:07 · 28 Dec',
      );
    });
  });
}
