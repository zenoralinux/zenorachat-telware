import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/reply_preview_style.dart';

void main() {
  group('shouldUseReplyPreviewIdentityAccent', () {
    test('keeps accents for incoming private and group messages', () {
      expect(
        shouldUseReplyPreviewIdentityAccent(
          isOutgoing: false,
          isChannel: false,
          isChannelGroupMirror: false,
        ),
        isTrue,
      );
    });

    test('uses neutral white for outgoing private and group messages', () {
      expect(
        shouldUseReplyPreviewIdentityAccent(
          isOutgoing: true,
          isChannel: false,
          isChannelGroupMirror: false,
        ),
        isFalse,
      );
    });

    test('keeps channel accents for outgoing channel posts', () {
      expect(
        shouldUseReplyPreviewIdentityAccent(
          isOutgoing: true,
          isChannel: true,
          isChannelGroupMirror: false,
        ),
        isTrue,
      );
    });

    test('keeps channel accents for outgoing channel mirrors', () {
      expect(
        shouldUseReplyPreviewIdentityAccent(
          isOutgoing: true,
          isChannel: false,
          isChannelGroupMirror: true,
        ),
        isTrue,
      );
    });
  });
}
