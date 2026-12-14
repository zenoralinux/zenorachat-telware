import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';

void main() {
  group('Zenora Web reaction policy', () {
    test('empty allowlist means all emojis are allowed', () {
      final policy = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'type': 'group',
          'is_member': 1,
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
          'is_member': 1,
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

    test('malformed allowlists fail closed for members and room admins', () {
      final malformedJson = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'is_member': 1,
          'reaction_emoji_allowlist': 'not-json',
        },
        currentUserId: '5',
      );
      final malformedItems = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'is_member': 1,
          'reaction_emoji_allowlist': <dynamic>['🔥', 42],
        },
        currentUserId: '5',
      );
      final roomAdmin = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'my_permissions': <String, dynamic>{'is_room_admin': 1},
          'reaction_emoji_allowlist': 'not-json',
        },
        currentUserId: '5',
      );

      expect(malformedJson.canReact, isFalse);
      expect(malformedJson.allows('👍'), isFalse);
      expect(malformedItems.canReact, isFalse);
      expect(roomAdmin.canReact, isFalse);
      expect(roomAdmin.allows('👍'), isFalse);
    });

    test('owner and site admin remain subject to the room allowlist', () {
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

      expect(owner.allows('🔥'), isTrue);
      expect(owner.allows('👍'), isFalse);
      expect(siteAdmin.allows('🔥'), isTrue);
      expect(siteAdmin.allows('👍'), isFalse);
      expect(owner.isCustom, isTrue);
      expect(siteAdmin.isCustom, isTrue);
    });

    test('room admins respect allowlist while disabled reactions stay disabled', () {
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

      expect(admin.allows('🔥'), isTrue);
      expect(admin.allows('👍'), isFalse);
      expect(admin.quickReactionEmojis, <String>['🔥']);
      expect(disabled.enabled, isFalse);
      expect(disabled.allows('🔥'), isFalse);
      expect(disabled.quickReactionEmojis, isEmpty);
    });

    test('non-members and banned viewers cannot react even on public rooms', () {
      final nonMember = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'owner_user_id': '99',
          'is_member': 0,
          'reaction_emoji_allowlist': <String>[],
        },
        currentUserId: '5',
      );
      final bannedMember = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'owner_user_id': '99',
          'is_member': 1,
          'is_banned': 1,
          'reaction_emoji_allowlist': <String>[],
        },
        currentUserId: '5',
      );

      expect(nonMember.enabled, isTrue);
      expect(nonMember.canReact, isFalse);
      expect(nonMember.allows('👍'), isFalse);
      expect(bannedMember.canReact, isFalse);
    });

    test('delegated managers cannot bypass a configured reaction allowlist', () {
      final manager = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'can_manage': 1,
          'is_member': 1,
          'reaction_emoji_allowlist': <String>['🧡'],
        },
        currentUserId: '5',
      );

      expect(manager.canReact, isTrue);
      expect(manager.allows('🧡'), isTrue);
      expect(manager.allows('👍'), isFalse);
      expect(manager.quickReactionEmojis, <String>['🧡']);
      expect(manager.isCustom, isTrue);
    });

    test('normal member receives quick reactions only from configured list', () {
      final policy = ZenoraReactionPolicy.fromRoomProfile(
        <String, dynamic>{
          'owner_user_id': '99',
          'is_member': 1,
          'reaction_emoji_allowlist': <String>['🎉', '👏', '💯', '🔥', '❤️', '👍', '😮'],
        },
        currentUserId: '5',
      );

      expect(policy.quickReactionEmojis, <String>['👍', '❤️', '🔥', '👏', '😮']);
      expect(policy.allowedEmojis, hasLength(7));
      expect(policy.allows('🎉'), isTrue);
      expect(policy.quickReactionEmojis, hasLength(5));
    });
  });
}
