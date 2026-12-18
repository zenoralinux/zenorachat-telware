import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';

void main() {
  group('Zenora room management permission contract', () {
    test('room profile exposes the Web public username and bio fields', () {
      expect(
        ZenoraRoomProfileRepository.roomPublicUsername(<String, dynamic>{
          'chat_id': '@zenora_updates',
        }),
        'zenora_updates',
      );
      expect(
        ZenoraRoomProfileRepository.roomBio(<String, dynamic>{
          'bio': 'Official announcements',
        }),
        'Official announcements',
      );
    });

    test('room profile identity omits empty values and uses authoritative count', () {
      expect(
        ZenoraRoomProfileRepository.roomPublicUsername(<String, dynamic>{
          'chat_id': ' ',
        }),
        isEmpty,
      );
      expect(
        ZenoraRoomProfileRepository.roomBio(<String, dynamic>{
          'bio': null,
        }),
        isEmpty,
      );
      expect(
        ZenoraRoomProfileRepository.roomMemberCount(
          <String, dynamic>{'member_count': '127'},
          fallback: 2,
        ),
        127,
      );
      expect(
        ZenoraRoomProfileRepository.roomMemberCount(
          <String, dynamic>{},
          fallback: 2,
        ),
        2,
      );
    });

    test('Change Info is independent from full room management', () {
      expect(
        ZenoraRoomProfileRepository.canEditRoomInfo(<String, dynamic>{
          'can_manage': 0,
          'can_manage_info': 1,
          'my_permissions': <String, dynamic>{},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canEditRoomInfo(<String, dynamic>{
          'can_manage': 0,
          'my_permissions': <String, dynamic>{
            'can_manage_info': 1,
          },
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canEditRoomInfo(<String, dynamic>{
          'can_manage': 0,
          'my_permissions': <String, dynamic>{
            'can_manage_info': 0,
          },
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canManageRoom(<String, dynamic>{
          'can_manage': 0,
          'can_manage_info': 1,
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canEditRoomInfo(<String, dynamic>{
          'can_manage': 0,
          'can_manage_info': 0,
        }),
        isFalse,
      );
    });

    test('owners and main site admins retain profile access', () {
      expect(
        ZenoraRoomProfileRepository.canEditRoomInfo(<String, dynamic>{
          'can_manage': 1,
          'can_manage_info': 0,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canManageRoom(<String, dynamic>{
          'can_manage': 1,
        }),
        isTrue,
      );
    });

    test('older Web payloads remain compatible when Change Info is absent', () {
      expect(
        ZenoraRoomProfileRepository.canEditRoomInfo(<String, dynamic>{
          'can_manage': 1,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canEditRoomInfo(<String, dynamic>{
          'can_manage': 0,
        }),
        isFalse,
      );
    });

    test('room deletion is limited to manageable groups and channels', () {
      expect(
        ZenoraRoomProfileRepository.canDeleteRoom(<String, dynamic>{
          'type': 'group',
          'can_manage': 1,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canDeleteRoom(<String, dynamic>{
          'type': 'channel',
          'can_manage': true,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canDeleteRoom(<String, dynamic>{
          'type': 'group',
          'can_manage': 0,
          'can_manage_info': 1,
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canDeleteRoom(<String, dynamic>{
          'type': 'private',
          'can_manage': 1,
        }),
        isFalse,
      );
    });

    test('visibility is owner/site-admin only', () {
      expect(
        ZenoraRoomProfileRepository.canManageVisibility(<String, dynamic>{
          'can_manage': 1,
          'can_manage_info': 1,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canManageVisibility(<String, dynamic>{
          'can_manage': 0,
          'can_manage_info': 1,
        }),
        isFalse,
      );
    });

    test('default permissions are group-only and owner/site-admin only', () {
      expect(
        ZenoraRoomProfileRepository.canEditGroupPermissions(<String, dynamic>{
          'type': 'group',
          'can_manage': 1,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canEditGroupPermissions(<String, dynamic>{
          'type': 'channel',
          'can_manage': 1,
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canEditGroupPermissions(<String, dynamic>{
          'type': 'group',
          'can_manage': 0,
          'can_manage_info': 1,
        }),
        isFalse,
      );
    });

    test('Manage Admins is a separate delegated permission', () {
      expect(
        ZenoraRoomProfileRepository.canManageAdmins(<String, dynamic>{
          'can_manage': 0,
          'my_permissions': <String, dynamic>{
            'can_manage_admins': 1,
          },
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canManageAdmins(<String, dynamic>{
          'can_manage': 1,
          'my_permissions': <String, dynamic>{
            'can_manage_admins': 0,
          },
        }),
        isFalse,
      );
    });

    test('management home opens for independently authorized administrators', () {
      expect(
        ZenoraRoomProfileRepository.canOpenManagementHome(<String, dynamic>{
          'my_permissions': <String, dynamic>{'can_manage_admins': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canOpenManagementHome(<String, dynamic>{
          'is_member': 1,
          'is_banned': 0,
          'my_permissions': <String, dynamic>{'is_room_admin': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canOpenManagementHome(<String, dynamic>{
          'my_permissions': <String, dynamic>{'is_super': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canOpenManagementHome(<String, dynamic>{
          'is_member': 1,
          'my_permissions': <String, dynamic>{},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canOpenManagementHome(<String, dynamic>{
          'is_member': 0,
          'is_banned': 1,
          'my_permissions': <String, dynamic>{'is_room_admin': 1},
        }),
        isFalse,
      );
    });

    test('Add Members policy follows the Web permission payload', () {
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 1,
          'my_permissions': <String, dynamic>{'can_invite_users': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 0,
          'is_banned': 0,
          'my_permissions': <String, dynamic>{'can_invite_users': 1},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 1,
          'is_banned': 1,
          'my_permissions': <String, dynamic>{'can_invite_users': 1},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 1,
          'my_permissions': <String, dynamic>{'is_room_admin': 1},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'group',
          'is_member': 1,
          'is_banned': 0,
          'chat_permissions': <String, dynamic>{'allow_member_add': 1},
          'my_permissions': <String, dynamic>{},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'group',
          'is_member': 1,
          'is_banned': 1,
          'chat_permissions': <String, dynamic>{'allow_member_add': 1},
          'my_permissions': <String, dynamic>{},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'group',
          'is_member': 1,
          'is_banned': 0,
          'chat_permissions': <String, dynamic>{'allow_member_add': 0},
          'my_permissions': <String, dynamic>{},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'my_permissions': <String, dynamic>{'is_super': 1},
        }),
        isTrue,
      );
    });

    test('group permissions default to the server-compatible enabled state', () {
      expect(
        ZenoraRoomProfileRepository.groupPermissionsFromRoom(<String, dynamic>{
          'type': 'group',
        }),
        ZenoraRoomProfileRepository.groupPermissionDefaults,
      );
    });

    test('group permissions normalize values without merging media controls', () {
      expect(
        ZenoraRoomProfileRepository.groupPermissionsFromRoom(<String, dynamic>{
          'chat_permissions': <String, dynamic>{
            'allow_messages': false,
            'allow_photos': 0,
            'allow_videos': '1',
            'allow_voice': true,
            'allow_video_notes': '0',
            'allow_music': 0,
            'allow_stickers': 1,
            'allow_gifs': false,
            'allow_reactions': '0',
            'allow_forwards': 1,
            'allow_member_add': '0',
          },
        }),
        <String, int>{
          'allow_messages': 0,
          'allow_photos': 0,
          'allow_videos': 1,
          'allow_voice': 1,
          'allow_video_notes': 0,
          'allow_music': 0,
          'allow_stickers': 1,
          'allow_gifs': 0,
          'allow_reactions': 0,
          'allow_forwards': 1,
          'allow_member_add': 0,
        },
      );
    });

    test('reaction allowlists parse JSON, deduplicate and preserve all mode', () {
      expect(
        ZenoraRoomProfileRepository.reactionEmojiAllowlistFromRoom({
          'reaction_emoji_allowlist': '["👍","❤️","👍"]',
        }),
        <String>['👍', '❤️'],
      );
      expect(
        ZenoraRoomProfileRepository.reactionEmojiAllowlistFromRoom({
          'chat_permissions': {
            'reaction_emoji_allowlist': ['🔥', '👏'],
          },
        }),
        <String>['🔥', '👏'],
      );
      expect(
        ZenoraRoomProfileRepository.reactionEmojiAllowlistFromRoom({
          'reaction_emoji_allowlist': '',
        }),
        isEmpty,
      );
    });

    test('malformed reaction allowlists never silently become all emojis', () {
      expect(
        () => ZenoraRoomProfileRepository.reactionEmojiAllowlistFromRoom({
          'reaction_emoji_allowlist': '{bad json',
        }),
        throwsFormatException,
      );
      expect(
        () => ZenoraRoomProfileRepository.reactionEmojiAllowlistFromRoom({
          'reaction_emoji_allowlist': {'not': 'a list'},
        }),
        throwsFormatException,
      );
    });

    test('reaction enabled flag supports nested and legacy room fields', () {
      expect(
        ZenoraRoomProfileRepository.reactionsEnabledFromRoom({
          'chat_permissions': {'allow_reactions': 0},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.reactionsEnabledFromRoom({
          'allow_reactions': '0',
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.reactionsEnabledFromRoom({
          'chat_permissions': {'allow_reactions': true},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.reactionsEnabledFromRoom({}),
        isTrue,
      );
    });

    test('public room usernames follow the Web validation contract', () {
      expect(
        ZenoraRoomProfileRepository.normalizePublicUsername(' @Zenora_Room '),
        'zenora_room',
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('zenora_room'),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('@zenora_room'),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('abc'),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('1zenora'),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('zenora_'),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('a' * 33),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('zenora__room'),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('zenora-room'),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('zenora room'),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.isValidPublicUsername('A' * 4),
        isTrue,
      );
    });

    test('invite tokens follow the server 48-character bearer format', () {
      expect(
        ZenoraRoomProfileRepository.isValidInviteToken('a' * 48),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.isValidInviteToken('A' * 48),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.isValidInviteToken('a' * 47),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.isValidInviteToken('g' * 48),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.isValidInviteToken('a' * 48 + '/extra'),
        isFalse,
      );
    });

    test('member count comes from the live profile payload', () {
      expect(
        ZenoraRoomProfileRepository.memberCount(<String, dynamic>{
          'member_count': 123,
        }),
        123,
      );
      expect(
        ZenoraRoomProfileRepository.memberCount(<String, dynamic>{
          'member_count': '47',
        }),
        47,
      );
      expect(
        ZenoraRoomProfileRepository.memberCount(<String, dynamic>{}),
        0,
      );
    });
    test('invite snapshot exposes pending request count from the server', () {
      final snapshot = ZenoraRoomInviteLinksSnapshot.fromJson({
        'ok': true,
        'invites': [
          {'id': 5, 'is_primary': 1},
        ],
        'pending_requests': 3,
        'visibility': 'private',
      });
      expect(snapshot.invites, hasLength(1));
      expect(snapshot.pendingRequests, 3);
      expect(snapshot.visibility, 'private');
    });

    test('join request page parses the server after-id cursor contract', () {
      final page = ZenoraRoomJoinRequestPage.fromJson({
        'requests': [
          {'id': 101, 'user_id': 9, 'username': 'member'},
        ],
        'total': 4,
        'has_more': true,
        'next_cursor': 101,
      });
      expect(page.requests.single['id'], 101);
      expect(page.total, 4);
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, 101);
    });

    test('channel discussion management is owner-scoped and channel-only', () {
      expect(
        ZenoraRoomProfileRepository.canManageChannelDiscussion({
          'type': 'channel',
          'can_manage': 1,
          'owner_user_id': 7,
        }, 7),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canManageChannelDiscussion({
          'type': 'channel',
          'can_manage': 1,
          'owner_user_id': 7,
        }, 8),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canManageChannelDiscussion({
          'type': 'group',
          'can_manage': 1,
          'owner_user_id': 7,
        }, 7),
        isFalse,
      );
    });

    test('room deletion is restricted to manageable group or channel rooms', () {
      expect(
        ZenoraRoomProfileRepository.canDeleteRoom({
          'type': 'group',
          'can_manage': 1,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canDeleteRoom({
          'type': 'channel',
          'can_manage': 1,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canDeleteRoom({
          'type': 'channel',
          'can_manage': 0,
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canDeleteRoom({
          'type': 'private',
          'can_manage': 1,
        }),
        isFalse,
      );
    });

    test('channel-group link snapshot preserves the linked group and choices', () {
      final snapshot = ZenoraChannelGroupLinksSnapshot.fromJson({
        'linked_group': {'id': 3, 'name': 'Discussion', 'member_count': 12},
        'groups': [
          {'id': 3, 'name': 'Discussion', 'is_connected': 1},
          {'id': 4, 'name': 'News Chat', 'is_connected': 0},
        ],
      });
      expect(snapshot.linkedGroup?['id'], 3);
      expect(snapshot.groups, hasLength(2));
    });

  });
}
