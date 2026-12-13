import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';

void main() {
  group('Zenora Web reaction policy', () {
    test('empty allowlist means all emojis are allowed', () {
      final policy = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'type': 'group',
          'chat_permissions': <String, dynamic>{'allow_reactions': 1},
          'reaction_emoji_allowlist': <String>[],
        },
        currentUserId: '5',
      );

      expect(policy.enabled, isTrue);
      expect(policy.allows('👍'), isTrue);
      expect(policy.allows('🧡'), isTrue);
      expect(policy.isCustom, isFalse);
    });

    test('custom allowlist filters quick reactions and picker options', () {
      final policy = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'type': 'group',
          'chat_permissions': <String, dynamic>{'allow_reactions': '1'},
          'reaction_emoji_allowlist': '["🔥","❤️","🔥"]',
          'owner_user_id': '99',
        },
        currentUserId: '5',
      );

      expect(policy.allows('🔥'), isTrue);
      expect(policy.allows('👍'), isFalse);
      expect(policy.quickReactionEmojis, <String>['❤️', '🔥']);
      expect(policy.isCustom, isTrue);
    });

    test('owner and site admin bypass the allowlist like Zenora Web', () {
      final owner = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'owner_user_id': '5',
          'reaction_emoji_allowlist': <String>['🔥'],
        },
        currentUserId: '5',
      );
      final siteAdmin = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'owner_user_id': '99',
          'reaction_emoji_allowlist': <String>['🔥'],
        },
        currentUserId: '5',
        isSiteAdmin: true,
      );

      expect(owner.allows('👍'), isTrue);
      expect(siteAdmin.allows('👍'), isTrue);
    });

    test('room admins bypass allowlist but disabled reactions stay disabled', () {
      final admin = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'my_permissions': <String, dynamic>{'is_room_admin': 1},
          'reaction_emoji_allowlist': <String>['🔥'],
        },
        currentUserId: '5',
      );
      final disabled = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'chat_permissions': <String, dynamic>{'allow_reactions': 0},
          'reaction_emoji_allowlist': <String>['🔥'],
        },
        currentUserId: '5',
      );

      expect(admin.allows('👍'), isTrue);
      expect(disabled.enabled, isFalse);
      expect(disabled.allows('🔥'), isFalse);
      expect(disabled.quickReactionEmojis, isEmpty);
    });

    test('normal member receives quick reactions only from configured list', () {
      final policy = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'owner_user_id': '99',
          'reaction_emoji_allowlist': <String>['🎉', '👏', '💯', '🔥', '❤️', '👍', '😮'],
        },
        currentUserId: '5',
      );

      expect(policy.quickReactionEmojis, <String>['👍', '❤️', '🔥', '👏', '😮', '🎉']);
    });
  });
}
