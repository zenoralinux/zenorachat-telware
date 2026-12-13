import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';

void main() {
  group('Zenora room management permission contract', () {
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
  });
}
