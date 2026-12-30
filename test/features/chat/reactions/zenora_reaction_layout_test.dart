import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_reaction_layout.dart';

void main() {
  group('Zenora reaction capsule geometry', () {
    test('matches Telegram standard capsule and emoji slot dimensions', () {
      expect(ZenoraReactionLayout.capsuleHeight, 26);
      expect(ZenoraReactionLayout.emojiSlotSize, 20);
    });

    test('uses 20dp avatars with 4dp overlap', () {
      expect(ZenoraReactionLayout.avatarSize, 20);
      expect(ZenoraReactionLayout.avatarOverlap, 4);
      expect(ZenoraReactionLayout.avatarAdvance, 16);
    });

    test('reserves the exact visible width for up to three avatars', () {
      expect(ZenoraReactionLayout.avatarStackWidth(0), 0);
      expect(ZenoraReactionLayout.avatarStackWidth(1), 20);
      expect(ZenoraReactionLayout.avatarStackWidth(2), 36);
      expect(ZenoraReactionLayout.avatarStackWidth(3), 52);
      expect(ZenoraReactionLayout.avatarStackWidth(4), 52);
    });

    test('positions avatar centers with consistent overlap', () {
      expect(ZenoraReactionLayout.avatarOffset(0), 0);
      expect(ZenoraReactionLayout.avatarOffset(1), 16);
      expect(ZenoraReactionLayout.avatarOffset(2), 32);
      expect(ZenoraReactionLayout.avatarOffset(3), 32);
    });

    test('uses Telegram trailing insets for avatars, counters and plain pills', () {
      expect(
        ZenoraReactionLayout.trailingInset(
          hasAvatars: true,
          hasCounter: false,
        ),
        3,
      );
      expect(
        ZenoraReactionLayout.trailingInset(
          hasAvatars: false,
          hasCounter: true,
        ),
        8,
      );
      expect(
        ZenoraReactionLayout.trailingInset(
          hasAvatars: false,
          hasCounter: false,
        ),
        3,
      );
    });
  });
}
