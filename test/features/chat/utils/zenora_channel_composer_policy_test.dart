import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_channel_composer_policy.dart';

void main() {
  group('zenoraChannelComposerMode', () {
    test('keeps the normal composer for users who can publish in a channel', () {
      expect(
        zenoraChannelComposerMode(
          isChannel: true,
          canSendMessages: true,
          isMuted: false,
        ),
        ZenoraChannelComposerMode.message,
      );
    });

    test('shows Mute for a read-only channel member when notifications are on', () {
      expect(
        zenoraChannelComposerMode(
          isChannel: true,
          canSendMessages: false,
          isMuted: false,
        ),
        ZenoraChannelComposerMode.mute,
      );
    });

    test('shows Unmute for a read-only channel member when notifications are muted', () {
      expect(
        zenoraChannelComposerMode(
          isChannel: true,
          canSendMessages: false,
          isMuted: true,
        ),
        ZenoraChannelComposerMode.unmute,
      );
    });

    test('does not replace a group or direct-message composer', () {
      expect(
        zenoraChannelComposerMode(
          isChannel: false,
          canSendMessages: false,
          isMuted: false,
        ),
        ZenoraChannelComposerMode.message,
      );
    });
  });

  group('supportsZenoraVisibleReadState', () {
    test('allows channel posts to advance the read cursor', () {
      expect(
        supportsZenoraVisibleReadState(
          isGroup: false,
          isPrivate: false,
          isChannel: true,
        ),
        isTrue,
      );
    });

    test('preserves group and private read-state support', () {
      expect(
        supportsZenoraVisibleReadState(
          isGroup: true,
          isPrivate: false,
          isChannel: false,
        ),
        isTrue,
      );
      expect(
        supportsZenoraVisibleReadState(
          isGroup: false,
          isPrivate: true,
          isChannel: false,
        ),
        isTrue,
      );
    });

    test('rejects unknown chat types', () {
      expect(
        supportsZenoraVisibleReadState(
          isGroup: false,
          isPrivate: false,
          isChannel: false,
        ),
        isFalse,
      );
    });
  });
}
